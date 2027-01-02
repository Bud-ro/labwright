//! DRAFT: What the library knows of the format: the ids of the fields of the objects of the front panel and block
//! diagram heaps, how a field is written, the kind of each class of object, the type codes, the built-in
//! functions and the tags of resources.

const std = @import("std");

const Bytes = @import("model/slice.zig").Bytes;
const Icon = @import("model/pictures.zig").Icon;
const Object = @import("model/tree.zig").Object;
const Paint = @import("model/geometry.zig").Paint;
const Type = @import("model/types.zig").Type;

/// DRAFT: The id of a field of an object.
pub const FieldId = enum(u16) {
    coord_x = 0x000,
    coord_y = 0x001,
    array_index = 0x015,
    /// DRAFT: no field: the id of the node that holds the root object of a heap
    heap_root = 0x018,
    cosm_fg_color = 0x020,
    cosm_color_b = 0x021,
    short_text = 0x022,
    content_color = 0x024,
    font_run_list = 0x025,
    rect26 = 0x026,
    font_run_start = 0x027,
    background_color = 0x028,
    text_color = 0x029,
    plot_color = 0x02a,
    border_color = 0x02b,
    bounds = 0x02d,
    buf_value = 0x02e,
    clump_num = 0x03a,
    con_id = 0x043,
    con_num = 0x044,
    connector_pane = 0x045,
    connector_tm = 0x048,
    con_terminals = 0x049,
    type_bounds = 0x04a,
    d_bounds = 0x04c,
    d_idx = 0x04d,
    dco_ref = 0x04f,
    dco_agg_ref = 0x050,
    // TODO: named only from the shape of its values
    dco_filler = 0x051,
    dco_list = 0x052,
    ddo_ref = 0x053,
    member_list = 0x055,
    reserved_flag = 0x059,
    description = 0x05a,
    frames = 0x05e,
    doc_bounds = 0x05f,
    dsw = 0x061,
    dyn_bounds = 0x062,
    container64 = 0x064,
    fg_color = 0x06f,
    first_node_idx = 0x072,
    format_style = 0x074,
    code = 0x075,
    // TODO: named from how it is drawn.
    /// DRAFT: of the express part of a call of an Express VI, the rows of its node: the span of the areas of the
    /// terminals drawn as rows
    rows_bounds = 0x07a,
    // TODO: named from how it is drawn.
    /// DRAFT: of the express part of a call of an Express VI, the band of its node above its rows, which holds its
    /// icon and its label, as wide as the node from its top, to one pixel below the top of its first row
    header_bounds = 0x087,
    how_grow = 0x089,
    i = 0x08a,
    // TODO: named from how it is drawn.
    /// DRAFT: of the express part of a call of an Express VI, where its node draws its icon: 32 pixels square,
    /// centered across the node
    icon_bounds = 0x08b,
    xnode_terminal_text = 0x08c,
    image_res_id = 0x08d,
    index = 0x090,
    inplace = 0x097,
    instr_style = 0x09a,
    key_mapping_list = 0x09d,
    label = 0x09e,
    last_signal_kind = 0x09f,
    path = 0x0a4,
    master_part = 0x0af,
    method_name = 0x0b6,
    min_pane_size = 0x0b7,
    n_rc = 0x0bf,
    n_vis_items = 0x0c0,
    node_name = 0x0c4,
    omid = 0x0c9,
    o_rc = 0x0ca,
    obj_flags = 0x0cb,
    omid_type_desc = 0x0ce,
    origin = 0x0d0,
    wire = 0x0d5,
    p_bounds = 0x0d6,
    pane_flags = 0x0da,
    pane_hierarchy = 0x0db,
    param_idx = 0x0dc,
    param_table_offset = 0x0dd,
    parm_index = 0x0de,
    part_role = 0x0df,
    part_order = 0x0e0,
    parts = 0x0e1,
    perm_dco_list = 0x0e4,
    preferred_inst_index = 0x0e8,
    prim_index = 0x0e9,
    prim_res_id = 0x0ea,
    priv_data_list = 0x0ec,
    rsrc_id = 0x0f8,
    root = 0x0f5,
    run_time_menu = 0x0fa,
    short_count = 0x106,
    signals = 0x108,
    src_dco_ref = 0x113,
    stamp = 0x114,
    signal_state = 0x115,
    // TODO: named only from the shape of its values
    ole_compound_file = 0x117,
    // TODO: named only from the texts it holds
    tip_texts = 0x118,
    struct_color = 0x119,
    images = 0x11f,
    table_flags = 0x120,
    // TODO: named only from the shape of its values
    td_offset = 0x127,
    term_bmps = 0x128,
    term_bounds = 0x129,
    term_hot_point = 0x12a,
    terminals = 0x12b,
    text_rec_field = 0x12d,
    thread = 0x12e,
    type_desc_index = 0x13a,
    win_flags = 0x144,
    objects = 0x14e,
    term_list_length = 0x158,
    ref_list_length = 0x159,
    h_grow_node_list_length = 0x15a,
    data_type_desc = 0x15b,
    total_bounds = 0x163,
    src_rect = 0x164,
    annex_ddo_flag = 0x17b,
    // TODO: named only from the shape of its values
    xcontrol_variant = 0x17c,
    cell_pos_row = 0x1b2,
    cell_pos_col = 0x1b3,
    flags = 0x1b8,
    loop_limit_dco_ref = 0x1bd,
    max_word_length = 0x1c0,
    override = 0x1c1,
    overflow = 0x1c2,
    quantize = 0x1c3,
    // TODO: named from its use.
    border_node_pairs = 0x1c6,
    // TODO: named from its use.
    left_border_node = 0x1c7,
    // TODO: named from its use.
    right_border_node = 0x1c8,
    border_node_pair = 0x1cf,
    data_val_ref_dco_ref = 0x1d0,
    tunnel_link_ref = 0x1e2,
    compressed_wire_table = 0x1e7,
    ring_values = 0x1ea,
    ring_disabled_indicies = 0x1eb,
    browse_options = 0x1f0,
    scale_d_min = 0x1f5,
    scale_d_max = 0x1f6,
    scale_d_start = 0x1f7,
    scale_d_incr = 0x1f8,
    scale_d_min_inc = 0x1f9,
    scale_d_multiplier = 0x1fa,
    array_selection_start = 0x216,
    array_selection_end = 0x217,
    std_num_min = 0x220,
    std_num_max = 0x221,
    std_num_inc = 0x222,
    prop_item_name = 0x231,
    prop_item_code = 0x232,
    dot_net_type_name = 0x23a,
    plot_image_list = 0x242,
    select_default_case = 0x254,
    select_n_right_type = 0x255,
    select_range_list = 0x256,
    // TODO: holds the ranges of a case structure in place of select_range_list in a few files; where its first two
    // fields are bytes, what they hold is not decoded.
    select_range_list_2 = 0x257,
    select_string_list = 0x258,
    default_data = 0x25a,
    parallel_schedule = 0x25c,
    state_data = 0x25d,
    min_but_size = 0x25e,
    static_parallel_instances = 0x263,
    select_sel_lab_flags = 0x266,
    const_value = 0x26c,
    debugging_enabled = 0x271,
    saved_size = 0x275,
    output_instance_number_from_p = 0x277,
    tunnel_type = 0x27e,
    default_tunnel_type = 0x27f,
    fpga_implementation = 0x280,
    mouse_wheel_support = 0x286,
    attached_object_ref = 0x289,
    attachment_ref = 0x28a,
    graph_value_list = 0x28d,
    default_value_matches_ctl_vi = 0x28f,
    fpga_enable_bounds_mux = 0x291,
    variable_name = 0x13e,
    line_numbers = 0x1a6,
    // TODO: named from its use.
    index_values = 0x215,
    // TODO: named from its use.
    selector_ref = 0x034,
    // TODO: named from its use.
    indexer = 0x094,
    // TODO: named from its use.
    iteration = 0x0a8,
    // TODO: named from its use.
    tunnel_ref = 0x0aa,
    // TODO: named from its use.
    left_registers = 0x0ab,
    // TODO: named from its use.
    peer_ref = 0x0b0,
    // TODO: named from its use.
    source_nodes = 0x0c3,
    // TODO: named from its use.
    property_items = 0x0ed,
    // TODO: named from its use.
    right_register = 0x0f7,
    // TODO: named from its use.
    selector_label = 0x102,
    // TODO: named from its use.
    sequence_frames = 0x105,
    // TODO: named from its use.
    shift_registers = 0x112,
    // TODO: named from its use.
    tunnels = 0x137,
    // TODO: named from its use.
    condition = 0x1be,
    // TODO: named from its use.
    tunnel_conditions = 0x282,
    // TODO: named from its use.
    condition_ref = 0x283,
    _,
};

pub const Field = struct {
    id: FieldId,
    holds: Holds = .number,
    width: Width = .fewest,

    /// DRAFT: What the leaves of a field hold. A leaf stores a run of bytes, empty, one to four long after its
    /// header, or counted when longer, or else stands for true.
    pub const Holds = enum(u8) {
        /// DRAFT: a number, its bytes big-endian two's complement
        number,
        /// DRAFT: true, or false as an empty leaf
        boolean,
        bytes,
        /// DRAFT: text in the file's code page
        text,
        /// DRAFT: texts in the file's code page, each a Pascal string, end to end
        texts,
        /// DRAFT: top, left, bottom and right, two bytes each
        rect,
        /// DRAFT: vertical and horizontal, two bytes each
        point,
        /// DRAFT: four bytes
        color,
        /// DRAFT: a value of the object's type: an integer or the word of a fixed-point number in the fewest bytes
        /// that hold it as two's complement, a float in the bytes of its own width
        typed_least,
        /// DRAFT: a value of the object's type, flattened, and one zero byte more when its bytes are all zero
        typed_flat,
        /// DRAFT: a type, as its place in the document's heap types, counted from 1
        type,
    };

    /// DRAFT: How many bytes the numbers of a field are written in.
    pub const Width = enum(u8) {
        /// DRAFT: the fewest that hold the number as a two's-complement integer
        fewest,
        four,
        two,
    };
};

// TODO: cosm_fg_color (0x020) and cosm_color_b (0x021) of objects of class 0 hold one byte in 2,080 fields, not read as
// colors; read as colors, their values have high bytes 0x2a to 0x80.
/// DRAFT: The fields of objects that hold other than numbers written in the fewest bytes. A list's items
/// take the declaration of the list's field.
pub const fields = [_]Field{
    .{ .id = .background_color, .holds = .color },
    .{ .id = .border_color, .holds = .color },
    .{ .id = .bounds, .holds = .rect },
    .{ .id = .buf_value, .holds = .texts },
    .{ .id = .content_color, .holds = .color },
    .{ .id = .type_bounds, .holds = .rect },
    .{ .id = .d_bounds, .holds = .rect },
    .{ .id = .doc_bounds, .holds = .rect },
    .{ .id = .dyn_bounds, .holds = .rect },
    .{ .id = .fg_color, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x041)), .holds = .boolean },
    .{ .id = .format_style, .holds = .text },
    .{ .id = .rows_bounds, .holds = .rect },
    .{ .id = .header_bounds, .holds = .rect },
    .{ .id = @fromBackingInt(@intCast(0x088)), .width = .four },
    .{ .id = .icon_bounds, .holds = .rect },
    .{ .id = .xnode_terminal_text, .holds = .text },
    .{ .id = .method_name, .holds = .text },
    .{ .id = .min_pane_size, .holds = .point },
    .{ .id = @fromBackingInt(@intCast(0x0b8)), .width = .four },
    .{ .id = .n_rc, .holds = .point },
    .{ .id = .node_name, .holds = .text },
    .{ .id = .path, .holds = .bytes },
    .{ .id = .omid_type_desc, .holds = .type },
    .{ .id = .omid, .width = .two },
    .{ .id = .o_rc, .holds = .point },
    .{ .id = .origin, .holds = .point },
    .{ .id = .p_bounds, .holds = .rect },
    .{ .id = .plot_color, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x0fe)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x103)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x10d)), .holds = .rect },
    .{ .id = .tip_texts, .holds = .text },
    .{ .id = .struct_color, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x11d)), .width = .four },
    .{ .id = .term_bounds, .holds = .rect },
    .{ .id = .term_hot_point, .holds = .point },
    .{ .id = .type_desc_index, .holds = .type },
    .{ .id = @fromBackingInt(@intCast(0x13c)), .holds = .boolean },
    .{ .id = .data_type_desc, .holds = .type },
    .{ .id = .total_bounds, .holds = .rect },
    .{ .id = .src_rect, .holds = .rect },
    .{ .id = @fromBackingInt(@intCast(0x1d1)), .holds = .boolean },
    .{ .id = .compressed_wire_table, .holds = .bytes },
    .{ .id = @fromBackingInt(@intCast(0x1fe)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x203)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x204)), .width = .four },
    .{ .id = .std_num_min, .holds = .typed_least },
    .{ .id = .std_num_max, .holds = .typed_least },
    .{ .id = .prop_item_name, .holds = .text },
    .{ .id = .std_num_inc, .holds = .typed_least },
    .{ .id = .default_data, .holds = .typed_flat },
    .{ .id = .select_string_list, .holds = .text },
    .{ .id = .ring_values, .holds = .typed_least },
    .{ .id = .min_but_size, .holds = .point },
    .{ .id = .const_value, .holds = .typed_flat },
    .{ .id = .debugging_enabled, .holds = .boolean },
    .{ .id = .saved_size, .holds = .rect },
    .{ .id = .output_instance_number_from_p, .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x281)), .holds = .boolean },
    .{ .id = .default_value_matches_ctl_vi, .holds = .boolean },
    .{ .id = .fpga_enable_bounds_mux, .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x292)), .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x299)), .holds = .boolean },
};

pub const KindOf = struct { kind: Object.Kind, classes: []const Object.Class };

/// DRAFT: The classes of the objects of kind control.
pub const control_classes = [_]Object.Class{ .icon_constant, .boolean, .numeric, .string, .array, .cluster, .refnum, .color_box, .enum_ring, .slide, .gauge, .path, .graph, .picture, .type_definition, .io_name, .automation_refnum, .combo_box, .waveform, .variant, .tab_control, .sub_panel, .time_stamp, .table, .waveform00e2, .listbox, .image, .radio_buttons, .xcontrol, .object_refnum, .enum014c, .set, .map, .tree_control, .polymorphic_selector, .tab_pages };

/// DRAFT: The kind of the objects of each class; an object of a class not named here is of kind `other`.
pub const kinds = [_]KindOf{
    .{ .kind = .frame, .classes = &.{ .frame, .math_script_frame } },
    .{ .kind = .wire, .classes = &.{.signal} },
    .{ .kind = .sub_vi, .classes = &.{ .sub_vi_call, .polymorphic_vi_call, .class_method_call, .class_method_call0124, .strict_static_vi_reference } },
    .{ .kind = .variable, .classes = &.{ .variable, .shared_variable } },
    .{ .kind = .vi_server_reference, .classes = &.{.vi_server_reference} },
    .{ .kind = .call_library, .classes = &.{.call_library} },
    .{ .kind = .property_node, .classes = &.{.property_node} },
    .{ .kind = .invoke_node, .classes = &.{ .invoke_node, .constructor_node } },
    .{ .kind = .node, .classes = &.{ .source_node, .bundle, .unbundle, .build_array, .index_bundle_cluster_array, .concatenate_strings, .decimate_array, .node0042, .index_array, .array_subset, .formula_node, .convert_unit, .scan_from_string, .format_into_string, .call_by_reference, .matlab_script_node, .replace_array_subset, .insert_into_array, .delete_from_array, .expression_node, .waveform_node, .event_data_node, .register_for_events, .event_refnum_node, .initialize_array, .reshape_array, .feedback_node, .math_script_sub_vi, .open_variable_connection, .write_variable, .feedback_initializer, .merge_errors, .python_node, .node0189, .node018b, .matlab_node } },
    .{ .kind = .primitive, .classes = &.{.primitive} },
    .{ .kind = .loop, .classes = &.{ .for_loop, .while_loop } },
    .{ .kind = .flat_sequence, .classes = &.{.flat_sequence} },
    .{ .kind = .structure, .classes = &.{ .stacked_sequence, .disable_structure, .event_structure, .timed_loop, .math_script_node, .sequence_frame, .xnode, .timed_loop_node } },
    .{ .kind = .case_structure, .classes = &.{.case_structure} },
    .{ .kind = .terminal_holder, .classes = &.{ .terminal_holder, .panel_terminal } },
    .{ .kind = .tunnel, .classes = &.{ .loop_tunnel, .case_tunnel, .disable_tunnel, .sequence_tunnel, .sequence_frame_tunnel, .in_place_border_terminal } },
    .{ .kind = .shift_register, .classes = &.{ .left_shift_register, .right_shift_register, .feedback_initializer_terminal, .feedback_terminal0144, .feedback_terminal0146 } },
    .{ .kind = .terminal, .classes = &.{ .expression_node_terminal, .tunnel_indexer, .iteration_terminal, .count_terminal, .sequence_local, .case_selector_terminal, .primitive_terminal, .sub_vi_terminal, .bundle_terminal, .unbundle_terminal, .index_bundle_cluster_array_terminal, .concatenate_strings_terminal, .decimate_array_terminal, .terminal0043, .index_array_terminal, .array_subset_terminal, .formula_node_terminal, .by_name_terminal, .variable_terminal, .call_library_terminal, .property_terminal, .ref_error_terminal, .scan_from_string_terminal, .format_into_string_terminal, .invoke_terminal, .matlab_script_terminal, .vi_server_reference_terminal, .replace_array_subset_terminal, .insert_into_array_terminal, .delete_from_array_terminal, .polymorphic_vi_terminal, .waveform_node_terminal, .event_data_terminal, .event_timeout_terminal, .register_for_events_terminal, .event_refnum_terminal, .timed_loop_terminal, .xnode_terminal, .initialize_array_terminal, .reshape_array_terminal, .math_script_terminal, .shared_variable_terminal, .primitive_cluster_terminal, .decompose_dco, .decompose_cluster_dco, .decompose_array_node_dco, .parallel_instances_terminal, .variable_connection_terminal, .merge_errors_terminal, .for_loop_conditional_terminal, .python_terminal, .terminal018c, .map_set_terminal, .matlab_terminal, .terminal018a, .feedback_initializer_part } },
    .{ .kind = .property_item, .classes = &.{.property_item} },
    .{ .kind = .label, .classes = &.{.text_label} },
    .{ .kind = .part, .classes = &.{ .chrome, .control_part, .item_list, .numeric_display, .case_selector_label } },
    .{ .kind = .picture_item_part, .classes = &.{.terminal_cluster} },
    .{ .kind = .scale, .classes = &.{.scale} },
    .{ .kind = .constant, .classes = &.{.constant} },
    .{ .kind = .control, .classes = &control_classes },
    .{ .kind = .dco, .classes = &.{.dco} },
    .{ .kind = .pane, .classes = &.{.pane} },
    .{ .kind = .arrow, .classes = &.{.attachment_arrow} },
    .{ .kind = .tip_strip, .classes = &.{.tip_strip} },
    .{ .kind = .express_vi_part, .classes = &.{.express_vi_part} },
    .{ .kind = .compound_arithmetic, .classes = &.{.compound_arithmetic} },
    .{ .kind = .compound_arithmetic_terminal, .classes = &.{.compound_arithmetic_terminal} },
    .{ .kind = .bundle_by_name, .classes = &.{.bundle_by_name} },
    .{ .kind = .build_array_terminal, .classes = &.{.build_array_terminal} },
    .{ .kind = .conditional_terminal, .classes = &.{.conditional_terminal} },
    .{ .kind = .in_place_element_structure, .classes = &.{.in_place_element_structure} },
    .{ .kind = .border_node, .classes = &.{ .decompose_array_node, .decompose_cluster_node, .decompose_match_node, .decompose_data_val_ref_node, .map_set_node } },
    .{ .kind = .root, .classes = &.{.root} },
    .{ .kind = .panel_root, .classes = &.{.panel_root} },
    .{ .kind = .connector_pane, .classes = &.{.connector_pane} },
    .{ .kind = .annex, .classes = &.{.annex} },
    .{ .kind = .tab_page, .classes = &.{.tab_page} },
    .{ .kind = .control_group, .classes = &.{.control_group} },
    .{ .kind = .list_item, .classes = &.{.list_item} },
    .{ .kind = .border_node_pair, .classes = &.{ .data_val_ref_poser_interface, .array_poser_interface, .cluster_poser_interface, .match_poser_interface, .in_place_part018f } },
};

const max_class = 1 << 9;

const kind_of = table: {
    @setEvalBranchQuota(1 << 12);
    var all: [max_class]Object.Kind = @splat(.other);
    for (kinds) |k| {
        for (k.classes) |c| {
            if (all[@backingInt(c)] != .other) @compileError("a class is of two kinds: " ++ @tagName(c));
            all[@backingInt(c)] = k.kind;
        }
    }
    break :table all;
};

/// DRAFT: The kind of the objects of `class`.
pub fn kindOf(class: Object.Class) Object.Kind {
    return if (@backingInt(class) < max_class) kind_of[@backingInt(class)] else .other;
}

/// DRAFT: A LabVIEW release, major then minor.
pub const Release = struct { major: u8, minor: u8 };

/// DRAFT: The LabVIEW that writes a field of `always` or `computed`, beside the version a file was saved as.
pub const Writer = enum(u8) {
    any,
    /// DRAFT: a LabVIEW before 10.0, in a file it saved
    before_10,
    /// DRAFT: LabVIEW 10.0 or later, in a file of its own version or one it saved for an earlier version
    from_10,
};

/// DRAFT: A field that LabVIEW writes on the objects of `classes` whatever its value, in files saved as a release
/// from `from` and before `before` that `writer` wrote. Every other field it writes only where its value differs
/// from its default, which the member that holds it declares.
pub const Always = struct { field: FieldId, classes: []const Object.Class, from: Release = .{ .major = 0, .minor = 0 }, before: Release = .{ .major = 255, .minor = 0 }, writer: Writer = .any };

pub const always = [_]Always{
    .{ .field = .bounds, .classes = &.{ .panel_root, .terminal_cluster, .source_node, .tab_page, .control_group } },
    .{ .field = .bounds, .classes = &.{.annex}, .before = .{ .major = 8, .minor = 6 } },
    .{ .field = .objects, .classes = &.{ .frame, .pane, .tab_page } },
    .{ .field = .signals, .classes = &.{.frame} },
    .{ .field = .terminals, .classes = &.{ .source_node, .signal, .while_loop, .disable_structure, .sequence_frame, .in_place_element_structure, .stacked_sequence } },
    .{ .field = .origin, .classes = &.{.pane}, .before = .{ .major = 8, .minor = 6 } },
    .{ .field = .select_string_list, .classes = &.{.case_structure}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .select_range_list, .classes = &.{.case_structure}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .const_value, .classes = &.{.constant}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .tunnels, .classes = &.{ .case_structure, .disable_structure, .event_structure, .for_loop, .while_loop, .in_place_element_structure, .sequence_frame, .stacked_sequence, .timed_loop, .timed_loop_node, .xnode } },
    .{ .field = .shift_registers, .classes = &.{ .for_loop, .while_loop } },
    .{ .field = .member_list, .classes = &.{ .cluster, .radio_buttons, .panel_root } },
    .{ .field = .browse_options, .classes = &.{.path}, .from = .{ .major = 9, .minor = 0 }, .before = .{ .major = 10, .minor = 0 }, .writer = .before_10 },
    .{ .field = .browse_options, .classes = &.{.path}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .tunnel_conditions, .classes = &.{ .for_loop, .while_loop }, .from = .{ .major = 12, .minor = 0 } },
    .{ .field = .image_res_id, .classes = &.{ .chrome, .text_label, .item_list, .case_selector_label, .numeric_display, .pane, .attachment_arrow } },
    .{ .field = .doc_bounds, .classes = &.{.pane} },
    .{ .field = .border_node_pairs, .classes = &.{.in_place_element_structure} },
    .{ .field = .p_bounds, .classes = &.{.root} },
    .{ .field = .d_bounds, .classes = &.{.root} },
    .{ .field = .mouse_wheel_support, .classes = &control_classes ++ .{.panel_root}, .from = .{ .major = 13, .minor = 0 } },
    .{ .field = .fpga_implementation, .classes = &.{.array}, .from = .{ .major = 12, .minor = 0 } },
    .{ .field = .fpga_enable_bounds_mux, .classes = &.{.array}, .from = .{ .major = 14, .minor = 0 } },
    .{ .field = .ring_disabled_indicies, .classes = &.{ .enum_ring, .polymorphic_selector }, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .ring_disabled_indicies, .classes = &.{ .enum_ring, .polymorphic_selector }, .from = .{ .major = 9, .minor = 0 }, .writer = .before_10 },
    .{ .field = .saved_size, .classes = &.{ .cluster, .radio_buttons }, .writer = .from_10 },
    .{ .field = .priv_data_list, .classes = &.{ .invoke_node, .constructor_node, .invoke_terminal, .property_terminal } },
    .{ .field = .property_items, .classes = &.{ .invoke_node, .constructor_node } },
    .{ .field = .data_type_desc, .classes = &.{.property_item} },
    .{ .field = .static_parallel_instances, .classes = &.{.for_loop}, .from = .{ .major = 9, .minor = 0 } },
    .{ .field = .parallel_schedule, .classes = &.{.for_loop}, .from = .{ .major = 9, .minor = 0 } },
    .{ .field = .debugging_enabled, .classes = &.{.for_loop}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .output_instance_number_from_p, .classes = &.{.for_loop}, .from = .{ .major = 11, .minor = 0 } },
};

/// DRAFT: A field whose value parse finds from the rest of the model, which LabVIEW writes on the objects of
/// `classes` in files saved as a release from `from` and before `before` that `writer` wrote, where it has a value:
/// emit writes it from the model.
pub const Computed = struct {
    field: FieldId,
    classes: []const Object.Class,
    from: Release = all.from,
    before: Release = all.before,
    writer: Writer = .any,

    /// DRAFT: The window of every release.
    pub const all: struct { from: Release, before: Release } = .{ .from = .{ .major = 0, .minor = 0 }, .before = .{ .major = 255, .minor = 0 } };
};

pub const computed = [_]Computed{
    .{ .field = .wire, .classes = &.{ .terminal_holder, .panel_terminal }, .before = .{ .major = 8, .minor = 6 } },
    .{ .field = .src_dco_ref, .classes = &.{ .index_array, .initialize_array, .reshape_array } },
    .{ .field = .saved_size, .classes = &.{.panel_root}, .writer = .from_10 },
};

/// DRAFT: A field that a heap in the split form writes on the objects of `classes` whatever its value; where the field
/// names a type, 0 names none.
pub const SplitAlways = struct { field: FieldId, classes: []const Object.Class };

pub const split_always = [_]SplitAlways{
    .{ .field = .type_desc_index, .classes = &.{
        .dco,                         .constant,                 .loop_tunnel,                  .tunnel_indexer,             .iteration_terminal,           .conditional_terminal,          .count_terminal,
        .left_shift_register,         .right_shift_register,     .sequence_tunnel,              .case_tunnel,                .case_selector_terminal,       .primitive_terminal,            .sub_vi_terminal,
        .bundle_terminal,             .build_array_terminal,     .concatenate_strings_terminal, .index_array_terminal,       .icon_constant,                .boolean,                       .numeric,
        .string,                      .array,                    .cluster,                      .refnum,                     .enum_ring,                    .path,                          .picture,
        .by_name_terminal,            .type_definition,          .variable_terminal,            .call_library_terminal,      .compound_arithmetic_terminal, .property_terminal,             .ref_error_terminal,
        .format_into_string_terminal, .invoke_terminal,          .vi_server_reference_terminal, .delete_from_array_terminal, .polymorphic_vi_terminal,      .sequence_frame_tunnel,         .event_data_terminal,
        .event_timeout_terminal,      .object_refnum,            .initialize_array_terminal,    .reshape_array_terminal,     .feedback_terminal0144,        .feedback_initializer_terminal, .feedback_terminal0146,
        .primitive_cluster_terminal,  .in_place_border_terminal, .decompose_dco,
    } },
    .{ .field = .connector_tm, .classes = &.{ .sub_vi_call, .call_by_reference, .polymorphic_vi_call } },
};

/// DRAFT: The fields LabVIEW writes only where their value differs from the default value of the object's type.
pub const type_defaulted = [_]FieldId{.default_data};

/// DRAFT: A field that LabVIEW writes on the objects of `classes` in place of `field`, which it then leaves out
/// whatever `always` says.
pub const Replacement = struct { field: FieldId, by: FieldId, classes: []const Object.Class };

pub const replacements = [_]Replacement{
    .{ .field = .select_range_list, .by = .select_range_list_2, .classes = &.{.case_structure} },
};

/// DRAFT: A field whose value LabVIEW holds in the data space on the objects of `classes`, in files that a release
/// before `before` saved: the object's td_offset names the entry of the data space of id 0 that holds it, and the
/// field is written with no bytes or not at all.
pub const DataSpaceHeld = struct { field: FieldId, classes: []const Object.Class, before: Release };

pub const data_space_held = [_]DataSpaceHeld{
    .{ .field = .const_value, .classes = &.{.constant}, .before = .{ .major = 10, .minor = 0 } },
    .{ .field = .default_data, .classes = &.{.dco}, .before = .{ .major = 10, .minor = 0 } },
};

/// DRAFT: The label of the member of the cluster a data space entry of a panel operation holds, in a file before
/// LabVIEW 10.0, that holds the default data of the control: beside it `udf`, the control's value, `txd`, `old` and
/// `ext`, which hold none.
pub const default_data_member = "dfd";

fn unnamed(n: u10) FieldId {
    return @fromBackingInt(n);
}

/// DRAFT: The order LabVIEW writes the fields of an object in, but where `placements` moves one.
pub const order = [_]FieldId{
    .con_id,                .obj_flags,                 .icon_bounds,         .header_bounds,                 .rows_bounds,            unnamed(0x07c),                .wire,                    .dco_ref,
    .part_role,             .part_order,                .master_part,         .how_grow,                      unnamed(0x0f5),          .sequence_frames,              unnamed(0x10d),           unnamed(0x11c),
    unnamed(0x0ba),         unnamed(0x0e5),             unnamed(0x0bc),       .con_terminals,                 .terminals,              .label,                        .bounds,                  unnamed(0x088),
    .parts,                 unnamed(0x0c6),             unnamed(0x0c5),       .pane_flags,                    .min_pane_size,          .short_count,                  unnamed(0x0c2),           .clump_num,
    .signal_state,          unnamed(0x134),             unnamed(0x02c),       unnamed(0x111),                 .win_flags,              .p_bounds,                     .d_bounds,                .origin,
    .doc_bounds,            .instr_style,               .plot_color,          unnamed(0x0b8),                 unnamed(0x0e3),          unnamed(0x0fe),                unnamed(0x147),           .objects,
    unnamed(0x07b),         .source_nodes,              .signals,             unnamed(0x155),                 unnamed(0x156),          .ref_list_length,              .h_grow_node_list_length, .rsrc_id,
    unnamed(0x0fb),         .run_time_menu,             unnamed(0x165),       unnamed(0x166),                 unnamed(0x172),          unnamed(0x171),                unnamed(0x174),           unnamed(0x175),
    unnamed(0x176),         unnamed(0x177),             unnamed(0x173),       unnamed(0x17a),                 .annex_ddo_flag,         unnamed(0x196),                unnamed(0x197),           unnamed(0x19b),
    .line_numbers,          .code,                      .left_border_node,    .right_border_node,             unnamed(0x1d1),          unnamed(0x1d3),                unnamed(0x1d6),           .compressed_wire_table,
    .last_signal_kind,      .description,               unnamed(0x054),       .prim_res_id,                   unnamed(0x107),          .type_desc_index,              .dsw,                     .dco_filler,
    unnamed(0x0cd),         .omid_type_desc,            .term_bounds,         unnamed(0x03c),                 .tunnel_ref,             .term_hot_point,               unnamed(0x05b),           .i,
    .indexer,               .peer_ref,                  .param_idx,           .prim_index,                    .parm_index,             .inplace,                      .term_bmps,               .left_registers,
    unnamed(0x0d1),         .right_register,            unnamed(0x126),       .variable_name,                 unnamed(0x145),          .data_type_desc,               unnamed(0x1b1),           unnamed(0x1bf),
    .max_word_length,       .override,                  .overflow,            .quantize,                      .tunnel_link_ref,        unnamed(0x1e4),                .prop_item_name,          .prop_item_code,
    unnamed(0x237),         unnamed(0x238),             unnamed(0x239),       .dot_net_type_name,             unnamed(0x23b),          unnamed(0x25f),                unnamed(0x260),           unnamed(0x262),
    unnamed(0x26a),         unnamed(0x26b),             unnamed(0x272),       unnamed(0x273),                 unnamed(0x276),          unnamed(0x02f),                .connector_tm,            .type_bounds,
    unnamed(0x06b),         unnamed(0x069),             .param_table_offset,  unnamed(0x063),                 unnamed(0x07d),          .preferred_inst_index,         unnamed(0x099),           .tunnels,
    .d_idx,                 .frames,                    .struct_color,        .selector_ref,                  .selector_label,         unnamed(0x104),                .border_node_pairs,       unnamed(0x1e8),
    .iteration,             .loop_limit_dco_ref,        .condition,           .shift_registers,               .select_default_case,    .select_n_right_type,          .select_range_list,       .select_range_list_2,
    .select_string_list,    .tunnel_type,               .default_tunnel_type, unnamed(0x281),                 .tunnel_conditions,      .dco_list,                     unnamed(0x047),           .dco_agg_ref,
    unnamed(0x08e),         unnamed(0x0a2),             unnamed(0x0bb),       unnamed(0x0b9),                 unnamed(0x0d4),          unnamed(0x0a9),                unnamed(0x0d3),           .perm_dco_list,
    .node_name,             unnamed(0x077),             unnamed(0x030),       .path,                          .omid,                   .src_dco_ref,                  .thread,                  unnamed(0x12f),
    unnamed(0x130),         .rect26,                    unnamed(0x0fd),       unnamed(0x152),                 unnamed(0x153),          unnamed(0x154),                unnamed(0x0a1),           unnamed(0x058),
    unnamed(0x1a0),         unnamed(0x1a1),             unnamed(0x1a2),       unnamed(0x1a3),                 .border_node_pair,       unnamed(0x1c9),                .data_val_ref_dco_ref,    unnamed(0x25b),
    .parallel_schedule,     .static_parallel_instances, .debugging_enabled,   .output_instance_number_from_p, unnamed(0x278),          unnamed(0x279),                unnamed(0x223),           unnamed(0x224),
    unnamed(0x225),         unnamed(0x226),             unnamed(0x227),       .condition_ref,                 .mouse_wheel_support,    unnamed(0x039),                unnamed(0x03b),           .ddo_ref,
    .member_list,           unnamed(0x068),             unnamed(0x085),       .method_name,                   unnamed(0x0b5),          unnamed(0x09c),                .n_rc,                    .o_rc,
    unnamed(0x0d9),         .pane_hierarchy,            unnamed(0x0e6),       .property_items,                .priv_data_list,         .stamp,                        .ole_compound_file,       unnamed(0x11a),
    unnamed(0x11e),         .table_flags,               unnamed(0x092),       .td_offset,                     .cosm_fg_color,          .con_num,                      unnamed(0x057),           unnamed(0x041),
    .dyn_bounds,            unnamed(0x076),             unnamed(0x086),       unnamed(0x03f),                 unnamed(0x0d8),          .short_text,                   .font_run_list,           unnamed(0x11d),
    unnamed(0x12c),         unnamed(0x078),             unnamed(0x079),       unnamed(0x132),                 unnamed(0x04e),          unnamed(0x071),                unnamed(0x139),           unnamed(0x0be),
    .cosm_color_b,          unnamed(0x13c),             .term_list_length,    unnamed(0x15e),                 unnamed(0x101),          unnamed(0x124),                unnamed(0x157),           unnamed(0x161),
    unnamed(0x103),         .border_color,              .total_bounds,        .src_rect,                      unnamed(0x150),          .xcontrol_variant,             unnamed(0x116),           unnamed(0x179),
    unnamed(0x14d),         .xnode_terminal_text,       .image_res_id,        .fg_color,                      .background_color,       .first_node_idx,               unnamed(0x0ff),           unnamed(0x100),
    unnamed(0x0fc),         .text_rec_field,            .format_style,        .index,                         .buf_value,              .n_vis_items,                  unnamed(0x15d),           unnamed(0x199),
    unnamed(0x1e6),         unnamed(0x042),             unnamed(0x13f),       unnamed(0x1ca),                 unnamed(0x1cb),          unnamed(0x06c),                unnamed(0x1cc),           unnamed(0x1cd),
    unnamed(0x1ce),         .browse_options,            .scale_d_min,         .scale_d_max,                   .scale_d_start,          .scale_d_incr,                 .scale_d_min_inc,         .scale_d_multiplier,
    unnamed(0x1fb),         unnamed(0x1fc),             unnamed(0x1fd),       unnamed(0x1fe),                 unnamed(0x1ff),          unnamed(0x200),                unnamed(0x201),           unnamed(0x202),
    unnamed(0x203),         unnamed(0x204),             unnamed(0x205),       unnamed(0x209),                 unnamed(0x20a),          unnamed(0x218),                unnamed(0x219),           unnamed(0x21b),
    unnamed(0x21c),         unnamed(0x21d),             unnamed(0x21e),       unnamed(0x21f),                 .std_num_min,            .std_num_max,                  .std_num_inc,             unnamed(0x023),
    unnamed(0x0d2),         unnamed(0x095),             unnamed(0x0f4),       .ring_values,                   .ring_disabled_indicies, unnamed(0x0b4),                unnamed(0x22a),           unnamed(0x22b),
    unnamed(0x22c),         unnamed(0x22d),             unnamed(0x22e),       unnamed(0x22f),                 unnamed(0x230),          unnamed(0x233),                unnamed(0x234),           unnamed(0x235),
    unnamed(0x236),         unnamed(0x23c),             unnamed(0x23d),       unnamed(0x23e),                 unnamed(0x23f),          unnamed(0x240),                unnamed(0x241),           .plot_image_list,
    unnamed(0x243),         unnamed(0x244),             unnamed(0x245),       unnamed(0x246),                 unnamed(0x247),          unnamed(0x248),                unnamed(0x249),           unnamed(0x24a),
    unnamed(0x24b),         unnamed(0x24c),             unnamed(0x24d),       unnamed(0x24e),                 unnamed(0x259),          .state_data,                   unnamed(0x16c),           unnamed(0x16d),
    .min_but_size,          unnamed(0x261),             unnamed(0x19a),       unnamed(0x1aa),                 unnamed(0x264),          .select_sel_lab_flags,         .const_value,             unnamed(0x26e),
    .saved_size,            .connector_pane,            .key_mapping_list,    unnamed(0x27c),                 unnamed(0x27d),          .fpga_implementation,          unnamed(0x287),           unnamed(0x288),
    .attached_object_ref,   .attachment_ref,            unnamed(0x28c),       .graph_value_list,              unnamed(0x28e),          .default_value_matches_ctl_vi, .fpga_enable_bounds_mux,  .index_values,
    .array_selection_start, .array_selection_end,       .default_data,        unnamed(0x292),                 unnamed(0x228),          unnamed(0x268),                unnamed(0x296),           unnamed(0x299),
    unnamed(0x29a),         unnamed(0x29b),             unnamed(0x29c),       unnamed(0x1b9),                 unnamed(0x1f2),          unnamed(0x1f3),                unnamed(0x1f4),           unnamed(0x0a6),
    unnamed(0x082),         .images,                    unnamed(0x206),       unnamed(0x207),                 unnamed(0x208),          unnamed(0x20c),                unnamed(0x20d),           unnamed(0x20e),
    unnamed(0x20f),         unnamed(0x135),             unnamed(0x083),       unnamed(0x210),                 unnamed(0x211),          unnamed(0x212),                unnamed(0x213),           unnamed(0x214),
};

/// DRAFT: A field that the objects of `classes` write just before or just after another, not where
/// `order` puts it.
pub const Placement = struct {
    classes: []const Object.Class,
    field: FieldId,
    side: Side,
    of: FieldId,

    pub const Side = enum(u8) { before, after };
};

pub const placements = [_]Placement{
    .{ .classes = &.{ .numeric, .slide, .enum_ring }, .field = .dsw, .side = .before, .of = unnamed(0x054) },
    .{ .classes = &.{.panel_terminal}, .field = .label, .side = .after, .of = unnamed(0x088) },
    .{ .classes = &.{.list_item}, .field = .label, .side = .after, .of = unnamed(0x0c5) },
    .{ .classes = &.{.property_terminal}, .field = .priv_data_list, .side = .before, .of = .property_items },
    .{ .classes = &.{.vi_server_reference}, .field = .ddo_ref, .side = .before, .of = .omid },
    .{ .classes = &.{.xcontrol}, .field = unnamed(0x179), .side = .before, .of = unnamed(0x116) },
    .{ .classes = &.{.property_item}, .field = .td_offset, .side = .before, .of = .type_desc_index },
};

/// DRAFT: A kind of record the model holds in a struct of its own: the struct declares the kind as `record`
/// and names its members as `recordSpec(kind).ids` names the fields.
pub const RecordKind = enum(u8) { text, font_run, case_range, graphic_image, picture_item, connector_terminal, browse_options };

/// DRAFT: The class of the records of a kind, the ids of their fields, the fields LabVIEW writes whatever their
/// value, and whether it leaves out an item of a list of them that holds no field. LabVIEW writes the fields of
/// these records in ascending order of id.
pub const RecordSpec = struct { class: u16, ids: type, always: []const u16 = &.{}, leaves_out_empty: bool = false };

pub fn recordSpec(comptime kind: RecordKind) RecordSpec {
    return switch (kind) {
        .text => .{ .class = 0x001, .ids = TextFieldId, .always = &.{ 0x021, 0x024 } },
        .font_run => .{ .class = 0x000, .ids = FontRunFieldId },
        .case_range => .{ .class = 0x3a2, .ids = CaseRangeFieldId, .always = &.{ 0x01f, 0x020, 0x021, 0x022, 0x023 } },
        .graphic_image => .{ .class = 0x258, .ids = GraphicImageFieldId, .always = &.{0x01f} },
        .picture_item => .{ .class = 0x320, .ids = PictureItemFieldId, .always = &.{ 0x01f, 0x020, 0x021, 0x022 } },
        .connector_terminal => .{ .class = 0x1f4, .ids = ConnectorTerminalFieldId, .leaves_out_empty = true },
        .browse_options => .{ .class = 0x38a, .ids = BrowseOptionsFieldId, .always = &.{ 0x01f, 0x020, 0x021, 0x022, 0x023, 0x024 } },
    };
}

pub const TextFieldId = enum(u16) { unknown_20 = 0x020, mode = 0x021, text = 0x022, bounds = 0x023, background_color = 0x024, runs = 0x025 };
pub const FontRunFieldId = enum(u16) { start = 0x027, font_index = 0x028, color = 0x029 };
pub const CaseRangeFieldId = enum(u16) { low = 0x01f, high = 0x020, low_bound = 0x021, high_bound = 0x022, frame = 0x023 };
pub const GraphicImageFieldId = enum(u16) { image_res_id = 0x01f, image_internals_res_id = 0x020 };
pub const PictureItemFieldId = enum(u16) { bounds = 0x01f, fg_color = 0x020, background_color = 0x021, image = 0x022 };
pub const ConnectorTerminalFieldId = enum(u16) { dco = 0x01f, unknown_20 = 0x020, bounds = 0x022 };
pub const BrowseOptionsFieldId = enum(u16) { prompt = 0x01f, pattern = 0x020, selection_mode = 0x021, start_path = 0x022, pattern_label = 0x023, button_text = 0x024 };

pub const RecordField = struct { class: Object.Class, id: FieldId, holds: Field.Holds = .number, width: Field.Width = .fewest };

fn record(class: u16, id: u16, holds: Field.Holds, width: Field.Width) RecordField {
    return .{ .class = @fromBackingInt(class), .id = @fromBackingInt(@intCast(id)), .holds = holds, .width = width };
}

/// DRAFT: The fields of records that hold other than numbers written in the fewest bytes.
pub const record_fields = [_]RecordField{
    record(0x000, 0x020, .text, .fewest),
    record(0x000, 0x029, .color, .four),
    record(0x001, 0x022, .text, .fewest),
    record(0x001, 0x023, .rect, .fewest),
    record(0x001, 0x024, .color, .fewest),
    record(0x190, 0x023, .number, .four),
    record(0x1f4, 0x022, .rect, .fewest),
    record(0x2e4, 0x020, .text, .fewest),
    record(0x320, 0x01f, .rect, .fewest),
    record(0x320, 0x020, .color, .fewest),
    record(0x320, 0x021, .color, .fewest),
    record(0x389, 0x028, .number, .four),
    record(0x389, 0x06f, .number, .four),
    record(0x38a, 0x01f, .text, .fewest),
    record(0x38a, 0x020, .text, .fewest),
    record(0x38a, 0x022, .bytes, .fewest),
    record(0x38a, 0x023, .text, .fewest),
    record(0x38a, 0x024, .text, .fewest),
    record(0x38c, 0x01f, .rect, .fewest),
    record(0x38c, 0x020, .number, .four),
    record(0x38d, 0x020, .text, .fewest),
    record(0x38f, 0x022, .number, .four),
    record(0x38f, 0x023, .number, .four),
    record(0x390, 0x020, .text, .fewest),
    record(0x390, 0x021, .number, .four),
    record(0x390, 0x022, .number, .four),
    record(0x394, 0x020, .number, .four),
    record(0x396, 0x01f, .number, .four),
    record(0x396, 0x027, .text, .fewest),
    record(0x396, 0x02a, .number, .four),
    record(0x396, 0x02b, .number, .four),
    record(0x397, 0x024, .number, .four),
    record(0x397, 0x02d, .number, .four),
    record(0x397, 0x02f, .boolean, .fewest),
    record(0x39a, 0x021, .boolean, .fewest),
    record(0x39c, 0x020, .boolean, .fewest),
    record(0x39c, 0x021, .boolean, .fewest),
    record(0x39d, 0x022, .number, .four),
    record(0x39d, 0x023, .number, .four),
    record(0x39d, 0x026, .rect, .fewest),
};

/// DRAFT: The code of a type descriptor, which says what the type is.
pub const TypeCode = enum(u8) {
    void = 0x00,
    i8 = 0x01,
    i16 = 0x02,
    i32 = 0x03,
    i64 = 0x04,
    u8 = 0x05,
    u16 = 0x06,
    u32 = 0x07,
    u64 = 0x08,
    sgl = 0x09,
    dbl = 0x0a,
    ext = 0x0b,
    complex_sgl = 0x0c,
    complex_dbl = 0x0d,
    complex_ext = 0x0e,
    enum_u8 = 0x15,
    enum_u16 = 0x16,
    enum_u32 = 0x17,
    unit_sgl = 0x19,
    unit_dbl = 0x1a,
    unit_ext = 0x1b,
    unit_complex_sgl = 0x1c,
    unit_complex_dbl = 0x1d,
    unit_complex_ext = 0x1e,
    boolean_u16 = 0x20,
    boolean = 0x21,
    string = 0x30,
    path = 0x32,
    picture = 0x33,
    c_string = 0x34,
    pascal_string = 0x35,
    tag = 0x37,
    sub_string = 0x3f,
    array = 0x40,
    array_data_pointer = 0x41,
    sub_array = 0x4f,
    cluster = 0x50,
    cluster_variant = 0x51,
    variant = 0x53,
    measure_data = 0x54,
    complex_fixed_point = 0x5e,
    fixed_point = 0x5f,
    block = 0x60,
    type_block = 0x61,
    void_block = 0x62,
    aligned_block = 0x63,
    repeated_block = 0x64,
    alignment_marker = 0x65,
    refnum = 0x70,
    typed_refnum = 0x71,
    set = 0x73,
    map = 0x74,
    ptr = 0x80,
    ptr_to = 0x83,
    function = 0xf0,
    typedef = 0xf1,
    poly_vi = 0xf2,
    untyped = 0xff,
    _,

    /// DRAFT: How a number of a type of the code is held.
    pub fn number(code: TypeCode) Type.Number {
        return switch (code) {
            .i8 => .i8,
            .i16 => .i16,
            .i32 => .i32,
            .i64 => .i64,
            .u8, .enum_u8 => .u8,
            .u16, .enum_u16 => .u16,
            .u32, .enum_u32 => .u32,
            .u64 => .u64,
            .sgl, .unit_sgl => .single,
            .dbl, .unit_dbl => .double,
            .ext, .unit_ext => .extended,
            .complex_sgl, .unit_complex_sgl => .complex_single,
            .complex_dbl, .unit_complex_dbl => .complex_double,
            .complex_ext, .unit_complex_ext => .complex_extended,
            .void, .boolean_u16, .boolean, .string, .path, .picture, .c_string, .pascal_string, .tag, .sub_string, .array, .array_data_pointer, .sub_array, .cluster, .cluster_variant, .variant, .measure_data, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .refnum, .typed_refnum, .set, .map, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => .none,
        };
    }

    /// DRAFT: The family of values a type of the code holds, by which a viewer draws it.
    pub fn family(code: TypeCode) Type.Family {
        return switch (code) {
            .void => .void,
            .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64 => .integer,
            .sgl, .dbl, .ext, .unit_sgl, .unit_dbl, .unit_ext => .float,
            .complex_sgl, .complex_dbl, .complex_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => .complex,
            .fixed_point => .fixed_point,
            .enum_u8, .enum_u16, .enum_u32 => .enumeration,
            .boolean_u16, .boolean => .boolean,
            .string, .c_string, .pascal_string, .sub_string => .string,
            .path => .path,
            .picture => .picture,
            .array, .array_data_pointer, .sub_array => .array,
            .cluster => .cluster,
            .variant => .variant,
            .refnum, .typed_refnum => .refnum,
            .function => .function,
            .typedef => .typedef,
            .tag => .tag,
            .cluster_variant, .measure_data, .complex_fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .set, .map, .ptr, .ptr_to, .poly_vi, .untyped, _ => .other,
        };
    }

    /// DRAFT: The text LabVIEW writes on a block diagram terminal of a type of the code: the representation of a
    /// number, TF of a boolean, abc of a string; empty where it writes none.
    pub fn terminalText(code: TypeCode) []const u8 {
        return switch (code) {
            .i8 => "I8",
            .i16 => "I16",
            .i32 => "I32",
            .i64 => "I64",
            .u8 => "U8",
            .u16 => "U16",
            .u32 => "U32",
            .u64 => "U64",
            .sgl => "SGL",
            .dbl => "DBL",
            .ext => "EXT",
            .complex_sgl => "CSG",
            .complex_dbl => "CDB",
            .complex_ext => "CXT",
            .boolean => "TF",
            .string, .c_string => "abc",
            .void, .enum_u8, .enum_u16, .enum_u32, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .boolean_u16, .path, .picture, .pascal_string, .tag, .sub_string, .array, .array_data_pointer, .sub_array, .cluster, .cluster_variant, .variant, .measure_data, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .refnum, .typed_refnum, .set, .map, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => "",
        };
    }

    /// DRAFT: Which member of `Type.as` a type of the code holds.
    pub fn shape(code: TypeCode) Type.Shape {
        return switch (code) {
            .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext => .numeric,
            .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => .unit,
            .enum_u8, .enum_u16, .enum_u32 => .enumeration,
            .string, .path, .picture, .sub_string => .string,
            .poly_vi => .poly,
            .tag => .tag,
            .array, .array_data_pointer, .sub_array => .array,
            .cluster, .map => .cluster,
            .function => .function,
            .measure_data => .measure,
            .refnum => .refnum,
            .ptr_to, .void_block, .alignment_marker, .set => .pointer,
            .block => .block,
            .aligned_block, .repeated_block => .block_of,
            .typedef => .typedef,
            .fixed_point => .fixed_point,
            .void, .boolean_u16, .boolean, .c_string, .variant, .ptr => .none,
            .pascal_string, .cluster_variant, .complex_fixed_point, .type_block, .typed_refnum, .untyped, _ => .unknown,
        };
    }
};

/// DRAFT: The kind of a refnum type.
pub const RefnumKind = enum(u16) {
    generic = 0x00,
    data_log = 0x01,
    byte_stream = 0x02,
    device = 0x03,
    occurrence = 0x04,
    tcp_connection = 0x05,
    auto_ref = 0x07,
    lv_object_control = 0x08,
    menu = 0x09,
    imaq = 0x0b,
    data_socket = 0x0d,
    visa = 0x0e,
    ivi = 0x0f,
    udp_connection = 0x10,
    notifier = 0x11,
    queue = 0x12,
    irda_connection = 0x13,
    user_defined = 0x14,
    user_defined_tag = 0x15,
    event_registration = 0x17,
    dot_net = 0x18,
    user_event = 0x19,
    callback = 0x1b,
    user_defined_tag_flattened = 0x1d,
    class_instance = 0x1e,
    bluetooth_connection = 0x1f,
    data_value_reference = 0x20,
    fifo = 0x21,
    tdms_file = 0x22,
    python_session = 0x23,
    matlab_session = 0x25,
    python_object = 0x26,
    _,

    /// DRAFT: Whether a refnum of the kind lists the types of its clients after its kind, and which member of
    /// `Refnum.as` it holds.
    pub fn layout(kind: RefnumKind) RefnumLayout {
        return switch (kind) {
            .data_log, .notifier, .queue, .user_event, .data_value_reference, .fifo => .{ .clients = true },
            .lv_object_control => .{ .clients = true, .holds = .control },
            .class_instance => .{ .clients = true, .holds = .class },
            .event_registration => .{ .holds = .event_registration },
            .dot_net => .{ .holds = .dot_net },
            .auto_ref => .{ .holds = .auto_ref },
            .visa => .{ .holds = .tag, .library = false },
            .ivi, .user_defined, .user_defined_tag, .user_defined_tag_flattened => .{ .holds = .tag },
            .generic, .byte_stream, .device, .occurrence, .tcp_connection, .menu, .imaq, .data_socket, .udp_connection, .irda_connection, .callback, .bluetooth_connection, .tdms_file, .python_session, .matlab_session, .python_object, _ => .{},
        };
    }
};

pub const RefnumLayout = struct {
    clients: bool = false,
    holds: Member = .none,
    /// DRAFT: whether a tag refnum names a library after its values
    library: bool = true,

    pub const Member = enum(u8) { none, control, class, event_registration, dot_net, auto_ref, tag };
};

/// DRAFT: The flavor of a measure type: which waveform or other measure it is.
pub const MeasureFlavor = enum(u16) {
    old_float64_waveform = 0x01,
    int16_waveform = 0x02,
    float64_waveform = 0x03,
    float32_waveform = 0x05,
    time_stamp = 0x06,
    digital_data = 0x07,
    digital_waveform = 0x08,
    dynamic_data = 0x09,
    float_ext_waveform = 0x0a,
    uint8_waveform = 0x0b,
    uint16_waveform = 0x0c,
    uint32_waveform = 0x0d,
    int8_waveform = 0x0e,
    int32_waveform = 0x0f,
    complex64_waveform = 0x10,
    complex128_waveform = 0x11,
    complex_ext_waveform = 0x12,
    int64_waveform = 0x13,
    uint64_waveform = 0x14,
    _,
};

/// DRAFT: A built-in function: the prim_res_id of its nodes and its name.
pub const Primitive = struct { id: u32, name: []const u8 };

/// DRAFT: Ascending by id.
pub const primitives = [_]Primitive{
    .{ .id = 1045, .name = "Complex To Polar" }, // TODO: named from its icon
    .{ .id = 1046, .name = "Re/Im To Complex" }, // TODO: named from its icon
    .{ .id = 1049, .name = "Sign" }, // TODO: named from its icon
    .{ .id = 1050, .name = "Add" }, // TODO: named from the ids of its neighbors
    .{ .id = 1051, .name = "Subtract" },
    .{ .id = 1052, .name = "Multiply" },
    .{ .id = 1053, .name = "Divide" },
    .{ .id = 1054, .name = "Absolute Value" }, // TODO: named from its icon
    .{ .id = 1055, .name = "Round To Nearest" },
    .{ .id = 1056, .name = "Quotient & Remainder" }, // TODO: named from its icon
    .{ .id = 1057, .name = "Increment" },
    .{ .id = 1058, .name = "Decrement" },
    .{ .id = 1059, .name = "Reciprocal" },
    .{ .id = 1060, .name = "Square Root" },
    .{ .id = 1061, .name = "And" }, // TODO: named from the ids of its neighbors
    .{ .id = 1062, .name = "Or" }, // TODO: named from the ids of its neighbors
    .{ .id = 1063, .name = "Exclusive Or" },
    .{ .id = 1064, .name = "Not" }, // TODO: named from the ids of its neighbors
    .{ .id = 1069, .name = "Negate" },
    .{ .id = 1070, .name = "Random Number (0-1)" },
    .{ .id = 1074, .name = "Scale By Power Of 2" }, // TODO: named from its icon
    .{ .id = 1075, .name = "Round Toward -Infinity" },
    .{ .id = 1076, .name = "Round Toward +Infinity" },
    .{ .id = 1077, .name = "Path To String" },
    .{ .id = 1078, .name = "String To Path" },
    .{ .id = 1080, .name = "Implies" }, // TODO: named from its icon
    .{ .id = 1081, .name = "Logical Shift" },
    .{ .id = 1082, .name = "Rotate" }, // TODO: named from its icon
    .{ .id = 1083, .name = "First Call?" },
    .{ .id = 1086, .name = "DataSocket Read" }, // TODO: named from the names files give its terminals
    .{ .id = 1102, .name = "Equal?" },
    .{ .id = 1103, .name = "Greater Or Equal?" }, // TODO: named from its icon
    .{ .id = 1104, .name = "Less Or Equal?" }, // TODO: named from its icon
    .{ .id = 1105, .name = "Not Equal?" },
    .{ .id = 1108, .name = "Max & Min" },
    .{ .id = 1110, .name = "Greater?" },
    .{ .id = 1111, .name = "Less?" },
    .{ .id = 1112, .name = "Empty String/Path?" },
    .{ .id = 1113, .name = "Equal To 0?" },
    .{ .id = 1114, .name = "Greater Or Equal To 0?" },
    .{ .id = 1115, .name = "Less Or Equal To 0?" },
    .{ .id = 1116, .name = "Not Equal To 0?" },
    .{ .id = 1117, .name = "Greater Than 0?" },
    .{ .id = 1118, .name = "Less Than 0?" },
    .{ .id = 1120, .name = "Sort 1D Array" },
    .{ .id = 1124, .name = "Printable?" }, // TODO: named from its icon
    .{ .id = 1127, .name = "In Range and Coerce" },
    .{ .id = 1128, .name = "Not A Number/Path/Refnum?" },
    .{ .id = 1140, .name = "To Byte Integer" },
    .{ .id = 1141, .name = "To Word Integer" }, // TODO: named from the ids of its neighbors
    .{ .id = 1142, .name = "To Long Integer" },
    .{ .id = 1143, .name = "To Unsigned Byte Integer" }, // TODO: named from the ids of its neighbors
    .{ .id = 1144, .name = "To Unsigned Word Integer" },
    .{ .id = 1145, .name = "To Unsigned Long Integer" },
    .{ .id = 1146, .name = "To Single Precision Float" }, // TODO: named from the ids of its neighbors
    .{ .id = 1147, .name = "To Double Precision Float" },
    .{ .id = 1150, .name = "Mantissa & Exponent" }, // TODO: named from its icon
    .{ .id = 1151, .name = "To Single Precision Complex" }, // TODO: named from its icon
    .{ .id = 1155, .name = "To Quad Integer" }, // TODO: named from its icon
    .{ .id = 1156, .name = "To Unsigned Quad Integer" }, // TODO: named from its icon
    .{ .id = 1162, .name = "Swap Bytes" }, // TODO: named from its icon
    .{ .id = 1163, .name = "Swap Words" }, // TODO: named from its icon
    .{ .id = 1164, .name = "Flatten To String" },
    .{ .id = 1165, .name = "Unflatten From String" }, // TODO: named from its icon
    .{ .id = 1166, .name = "Type Cast" },
    .{ .id = 1167, .name = "Boolean To (0,1)" },
    .{ .id = 1168, .name = "Array To Cluster" }, // TODO: named from its icon
    .{ .id = 1169, .name = "Cluster To Array" },
    .{ .id = 1170, .name = "Split Number" }, // TODO: named from its icon
    .{ .id = 1171, .name = "Join Numbers" },
    .{ .id = 1180, .name = "Number To Decimal String" },
    .{ .id = 1181, .name = "Number To Hexadecimal String" }, // TODO: named from its icon
    .{ .id = 1184, .name = "Decimal String To Number" },
    .{ .id = 1185, .name = "Hexadecimal String To Number" }, // TODO: named from its icon
    .{ .id = 1187, .name = "Fract/Exp String To Number" }, // TODO: named from its icon
    .{ .id = 1188, .name = "To Upper Case" }, // TODO: named from its icon
    .{ .id = 1189, .name = "To Lower Case" },
    .{ .id = 1200, .name = "Sine" }, // TODO: named from its icon
    .{ .id = 1201, .name = "Cosine" }, // TODO: named from its icon
    .{ .id = 1209, .name = "Natural Logarithm" },
    .{ .id = 1210, .name = "Logarithm Base 10" }, // TODO: named from its icon
    .{ .id = 1212, .name = "Power Of 10" }, // TODO: named from its icon
    .{ .id = 1213, .name = "Power Of X" }, // TODO: named from its icon
    .{ .id = 1300, .name = "Tick Count (ms)" },
    .{ .id = 1302, .name = "Wait (ms)" },
    .{ .id = 1303, .name = "Get Date/Time In Seconds" },
    .{ .id = 1308, .name = "Date/Time To Seconds" }, // TODO: named from its icon
    .{ .id = 1309, .name = "Seconds To Date/Time" }, // TODO: named from its icon
    .{ .id = 1327, .name = "Wait Until Next ms Multiple" },
    .{ .id = 1328, .name = "Wait For Front Panel Activity" }, // TODO: named from the names files give its terminals
    .{ .id = 1340, .name = "One Button Dialog" },
    .{ .id = 1341, .name = "Two Button Dialog" },
    .{ .id = 1350, .name = "Stop" }, // TODO: named from its icon
    .{ .id = 1352, .name = "Quit LabVIEW" }, // TODO: named from its icon
    .{ .id = 1355, .name = "Control Online Help" }, // TODO: named from the names files give its terminals
    .{ .id = 1419, .name = "Build Path" },
    .{ .id = 1420, .name = "Strip Path" },
    .{ .id = 1421, .name = "Is Path And Not Empty?" }, // TODO: named from its icon
    .{ .id = 1422, .name = "Array Of Strings To Path" }, // TODO: named from its icon
    .{ .id = 1423, .name = "Path To Array Of Strings" }, // TODO: named from its icon
    .{ .id = 1425, .name = "VI Library" },
    .{ .id = 1426, .name = "Current VI's Path" },
    .{ .id = 1435, .name = "Temporary Directory" }, // TODO: named from its icon
    .{ .id = 1502, .name = "String Length" },
    .{ .id = 1503, .name = "String Subset" },
    .{ .id = 1506, .name = "Number To Fractional String" }, // TODO: named from its icon
    .{ .id = 1510, .name = "Pick Line" },
    .{ .id = 1511, .name = "Append True/False String" }, // TODO: named from the names files give its terminals
    .{ .id = 1512, .name = "Format Value" }, // TODO: named from the names files give its terminals
    .{ .id = 1516, .name = "Select" },
    .{ .id = 1533, .name = "Match True/False String" }, // TODO: named from the names files give its terminals
    .{ .id = 1534, .name = "Scan Value" }, // TODO: named from its icon
    .{ .id = 1535, .name = "Match Pattern" },
    .{ .id = 1537, .name = "Reverse String" }, // TODO: named from its icon
    .{ .id = 1538, .name = "Search/Split String" },
    .{ .id = 1539, .name = "Spreadsheet String To Array" },
    .{ .id = 1540, .name = "Array To Spreadsheet String" },
    .{ .id = 1600, .name = "Get Date/Time String" }, // TODO: named from the names files give its terminals
    .{ .id = 1606, .name = "Rotate Left With Carry" }, // TODO: named from the ids of its neighbors
    .{ .id = 1607, .name = "Rotate Right With Carry" },
    .{ .id = 1608, .name = "String To Byte Array" },
    .{ .id = 1609, .name = "Byte Array To String" },
    .{ .id = 1610, .name = "Request Deallocation" }, // TODO: named from the names files give its terminals
    .{ .id = 1701, .name = "Wait on Occurrence" }, // TODO: named from the names files give its terminals
    .{ .id = 1710, .name = "IP To String" }, // TODO: named from its icon
    .{ .id = 1711, .name = "String To IP" }, // TODO: named from its icon
    .{ .id = 1712, .name = "TCP Wait On Listener" }, // TODO: named from the names files give its terminals
    .{ .id = 1713, .name = "TCP Close Connection" }, // TODO: named from its icon
    .{ .id = 1714, .name = "TCP Write" }, // TODO: named from its icon
    .{ .id = 1715, .name = "TCP Open Connection" }, // TODO: named from its icon
    .{ .id = 1716, .name = "TCP Read" }, // TODO: named from its icon
    .{ .id = 1717, .name = "TCP Create Listener" }, // TODO: named from the names files give its terminals
    .{ .id = 1723, .name = "UDP Open" }, // TODO: named from its icon
    .{ .id = 1724, .name = "UDP Read" }, // TODO: named from its icon
    .{ .id = 1725, .name = "UDP Write" }, // TODO: named from its icon
    .{ .id = 1726, .name = "UDP Close" }, // TODO: named from its icon
    .{ .id = 1809, .name = "Array Size" },
    .{ .id = 1814, .name = "Number To Boolean Array" }, // TODO: named from the ids of its neighbors
    .{ .id = 1815, .name = "Boolean Array To Number" },
    .{ .id = 1900, .name = "Reverse 1D Array" },
    .{ .id = 1901, .name = "Search 1D Array" },
    .{ .id = 1902, .name = "Transpose 2D Array" },
    .{ .id = 1903, .name = "Add Array Elements" },
    .{ .id = 1904, .name = "Multiply Array Elements" }, // TODO: named from its icon
    .{ .id = 1905, .name = "Interpolate 1D Array" },
    .{ .id = 1906, .name = "Rotate 1D Array" },
    .{ .id = 1907, .name = "Array Max & Min" },
    .{ .id = 1908, .name = "Split 1D Array" }, // TODO: named from its icon
    .{ .id = 1909, .name = "Threshold 1D Array" }, // TODO: named from its icon
    .{ .id = 1910, .name = "Or Array Elements" },
    .{ .id = 1911, .name = "And Array Elements" },
    .{ .id = 1922, .name = "VISA Close" }, // TODO: named from its icon
    .{ .id = 1925, .name = "VISA Read" },
    .{ .id = 1926, .name = "VISA Write" }, // TODO: named from the names files give its terminals
    .{ .id = 1927, .name = "VISA Clear" }, // TODO: named from its icon
    .{ .id = 1940, .name = "VISA Disable Event" }, // TODO: named from its icon
    .{ .id = 1941, .name = "VISA Discard Events" }, // TODO: named from its icon
    .{ .id = 1942, .name = "VISA Enable Event" }, // TODO: named from the names files give its terminals
    .{ .id = 1993, .name = "VISA Lock" },
    .{ .id = 1999, .name = "Call Chain" },
    .{ .id = 2010, .name = "TDMS Write" }, // TODO: named from its icon
    .{ .id = 2011, .name = "TDMS Read" }, // TODO: named from its icon
    .{ .id = 2012, .name = "TDMS Open" }, // TODO: named from its icon
    .{ .id = 2013, .name = "TDMS Close" }, // TODO: named from its icon
    .{ .id = 2014, .name = "TDMS Set Properties" }, // TODO: named from its icon
    .{ .id = 2016, .name = "TDMS List Contents" }, // TODO: named from its icon
    .{ .id = 2073, .name = "Create User Event" },
    .{ .id = 2074, .name = "Generate User Event" },
    .{ .id = 2075, .name = "Destroy User Event" },
    .{ .id = 2076, .name = "Unregister For Events" },
    .{ .id = 2302, .name = "VISA Flush I/O Buffer" }, // TODO: named from the names files give its terminals
    .{ .id = 2308, .name = "VISA Open" }, // TODO: named from its icon
    .{ .id = 2401, .name = "Swap Values" }, // TODO: named from the names files give its terminals
    .{ .id = 2402, .name = "Coerce To Type" },
    .{ .id = 2408, .name = "New Data Value Reference" },
    .{ .id = 2409, .name = "Delete Data Value Reference" },
    .{ .id = 2416, .name = "Assert Structural Type Match" },
    .{ .id = 2451, .name = "Empty Collection?" },
    .{ .id = 2452, .name = "Insert Into Set" },
    .{ .id = 2456, .name = "Insert Into Map" }, // TODO: named from the names files give its terminals
    .{ .id = 2457, .name = "Remove From Map" }, // TODO: named from the names files give its terminals
    .{ .id = 2458, .name = "Look In Map" }, // TODO: named from the names files give its terminals
    .{ .id = 3913, .name = "Replace Substring" }, // TODO: named from the names files give its terminals
    .{ .id = 3914, .name = "Search and Replace String" },
    .{ .id = 5560, .name = "To Time Stamp" }, // TODO: named from its icon
    .{ .id = 5561, .name = "To Fixed-Point" },
    .{ .id = 5566, .name = "Fixed-Point To Integer Cast" }, // TODO: named from its icon
    .{ .id = 5567, .name = "Integer To Fixed-Point Cast" }, // TODO: named from its icon
    .{ .id = 8000, .name = "Automation Open" },
    .{ .id = 8003, .name = "Variant To Data" },
    .{ .id = 8010, .name = "Open VI Reference" },
    .{ .id = 8011, .name = "Close Reference" },
    .{ .id = 8012, .name = "Open Application Reference" }, // TODO: named from the names files give its terminals
    .{ .id = 8013, .name = "Open VI Object Reference" }, // TODO: named from the names files give its terminals
    .{ .id = 8015, .name = "New VI Object" },
    .{ .id = 8016, .name = "To More Specific Class" },
    .{ .id = 8017, .name = "To More Generic Class" }, // TODO: named from its icon
    .{ .id = 8018, .name = "Preserve Run-Time Class" }, // TODO: named from its icon
    .{ .id = 8050, .name = "Open/Create/Replace File" },
    .{ .id = 8051, .name = "Read From Binary File" }, // TODO: named from its icon
    .{ .id = 8052, .name = "Close File" },
    .{ .id = 8053, .name = "Copy" }, // TODO: named from its icon
    .{ .id = 8055, .name = "Create Folder" },
    .{ .id = 8056, .name = "Delete" },
    .{ .id = 8058, .name = "File Dialog" },
    .{ .id = 8062, .name = "Get File Position" }, // TODO: named from its icon
    .{ .id = 8063, .name = "Get File Size" },
    .{ .id = 8065, .name = "Get Permissions" }, // TODO: named from its icon
    .{ .id = 8068, .name = "Move" }, // TODO: named from its icon
    .{ .id = 8070, .name = "Read from Text File" },
    .{ .id = 8073, .name = "Set File Position" },
    .{ .id = 8074, .name = "Set File Size" }, // TODO: named from its icon
    .{ .id = 8076, .name = "Set Permissions" }, // TODO: named from its icon
    .{ .id = 8078, .name = "Write To Binary File" }, // TODO: named from its icon
    .{ .id = 8080, .name = "Write to Text File" },
    .{ .id = 8082, .name = "File/Directory Info" },
    .{ .id = 8083, .name = "List Folder" }, // TODO: named from its icon
    .{ .id = 8100, .name = "Format Date/Time String" },
    .{ .id = 8101, .name = "Scan String For Tokens" }, // TODO: named from the names files give its terminals
    .{ .id = 8201, .name = "To Variant" },
    .{ .id = 8202, .name = "Flattened String To Variant" }, // TODO: named from its icon
    .{ .id = 8203, .name = "Variant To Flattened String" },
    .{ .id = 8204, .name = "Set Variant Attribute" },
    .{ .id = 8205, .name = "Get Variant Attribute" },
    .{ .id = 8206, .name = "Delete Variant Attribute" }, // TODO: named from the names files give its terminals
    .{ .id = 8401, .name = "Unflatten From XML" },
    .{ .id = 8402, .name = "Flatten To XML" },
    .{ .id = 8507, .name = "Matrix Size" }, // TODO: named from its icon
    .{ .id = 8509, .name = "Transpose Matrix" },
    .{ .id = 9000, .name = "Current VI's Menubar" },
    .{ .id = 9003, .name = "Insert Menu Items" },
    .{ .id = 9004, .name = "Delete Menu Items" }, // TODO: named from the names files give its terminals
    .{ .id = 9005, .name = "Get Menu Item Info" }, // TODO: named from the names files give its terminals
    .{ .id = 9006, .name = "Set Menu Item Info" }, // TODO: named from the names files give its terminals
    .{ .id = 9101, .name = "Obtain Notifier" },
    .{ .id = 9102, .name = "Release Notifier" },
    .{ .id = 9103, .name = "Get Notifier Status" }, // TODO: named from the names files give its terminals
    .{ .id = 9104, .name = "Send Notification" },
    .{ .id = 9105, .name = "Wait on Notification" },
    .{ .id = 9108, .name = "Obtain Queue" },
    .{ .id = 9109, .name = "Release Queue" },
    .{ .id = 9110, .name = "Get Queue Status" },
    .{ .id = 9111, .name = "Enqueue Element" },
    .{ .id = 9113, .name = "Dequeue Element" },
    .{ .id = 9114, .name = "Flush Queue" }, // TODO: named from the names files give its terminals
    .{ .id = 9129, .name = "Enqueue Element At Opposite End" },
    .{ .id = 9130, .name = "Lossy Enqueue Element" }, // TODO: named from the names files give its terminals
    .{ .id = 23059, .name = "Square" }, // TODO: named from its icon
    .{ .id = 23063, .name = "Empty Array?" },
    .{ .id = 23783, .name = "Close Variable Connection" },
    .{ .id = 24001, .name = "RT FIFO Read" },
    .{ .id = 24002, .name = "RT FIFO Write" },
    .{ .id = 24130, .name = "CPU Information" }, // TODO: named from the names files give its terminals
    .{ .id = 24201, .name = "Flatten To JSON" },
    .{ .id = 24202, .name = "Unflatten From JSON" }, // TODO: named from its icon
    .{ .id = 24206, .name = "Open Python Session" }, // TODO: named from its icon
    .{ .id = 24207, .name = "Close Python Session" }, // TODO: named from its icon
    .{ .id = 24208, .name = "Open MATLAB Session" },
    .{ .id = 24209, .name = "Close MATLAB Session" },
};

/// DRAFT: The side of the square node of a built-in function, in pixels.
pub const primitive_side = 32;

// TODO: measured from the wires of the corpus and, where it can be read, from where the reference draws each
// function's icon; where a function's icon lies in its node is not stored, and no rule over the term_bounds of
// its terminals, their count or their sides is found to give these offsets.
/// DRAFT: Where the term_bounds of the terminals of a built-in function count from in its node, along one axis,
/// for the functions whose terminals do not lie where centering places them: `at` pixels from the node's top or
/// left. The terminals of every other function lie in a box centered in the node, a pixel nearer its bottom right
/// where the box leaves an odd count of pixels.
pub const IconOffset = struct {
    id: u32,
    axis: Axis,
    at: i16,

    /// DRAFT: One of the two axes of the heap's coordinates.
    pub const Axis = enum(u8) { v, h };
};

pub const icon_offsets = [_]IconOffset{
    .{ .id = 1062, .axis = .h, .at = 6 },
    .{ .id = 1070, .axis = .h, .at = 8 },
    .{ .id = 1070, .axis = .v, .at = 5 },
    .{ .id = 1083, .axis = .h, .at = 10 },
    .{ .id = 1083, .axis = .v, .at = 8 },
    .{ .id = 1425, .axis = .h, .at = 4 },
    .{ .id = 1435, .axis = .h, .at = 4 },
    .{ .id = 1435, .axis = .v, .at = 8 },
    .{ .id = 1502, .axis = .v, .at = 7 },
    .{ .id = 1516, .axis = .h, .at = 2 },
    .{ .id = 1516, .axis = .v, .at = 2 },
    .{ .id = 1537, .axis = .h, .at = 1 },
    .{ .id = 1608, .axis = .h, .at = 3 },
    .{ .id = 1609, .axis = .h, .at = 3 },
    .{ .id = 1701, .axis = .h, .at = 6 },
    .{ .id = 1809, .axis = .v, .at = 5 },
    .{ .id = 2452, .axis = .v, .at = 0 },
    .{ .id = 2456, .axis = .v, .at = 0 },
    .{ .id = 2457, .axis = .v, .at = 0 },
    .{ .id = 2458, .axis = .v, .at = 0 },
    .{ .id = 3915, .axis = .v, .at = 2 },
    .{ .id = 5566, .axis = .v, .at = 1 },
    .{ .id = 5567, .axis = .v, .at = 1 },
    .{ .id = 8016, .axis = .v, .at = 0 },
    .{ .id = 8018, .axis = .v, .at = 0 },
    .{ .id = 8401, .axis = .v, .at = 0 },
    .{ .id = 8402, .axis = .v, .at = 0 },
    .{ .id = 23059, .axis = .v, .at = 5 },
};

/// DRAFT: The picture LabVIEW draws for the nodes of a built-in function that have the facts of the row: the
/// prim_res_id `function`, and the bits of its obj_flags that `obj_flags_mask` holds equal to `obj_flags`. A PNG
/// file, transparent outside the picture.
pub const FunctionIcon = struct {
    function: u32,
    obj_flags: u32 = 0,
    obj_flags_mask: u32 = 0,
    png: Bytes,
};

/// DRAFT: Of the rows whose facts a node has, LabVIEW draws that of the most bits in `obj_flags_mask`, the last of
/// those.
pub const function_icons = [_]FunctionIcon{
    .{ .function = 1045, .png = .of(@embedFile("icons/1045.png")) },
    .{ .function = 1046, .png = .of(@embedFile("icons/1046.png")) },
    .{ .function = 1049, .png = .of(@embedFile("icons/1049.png")) },
    .{ .function = 1050, .png = .of(@embedFile("icons/1050.png")) },
    .{ .function = 1051, .png = .of(@embedFile("icons/1051.png")) },
    .{ .function = 1052, .png = .of(@embedFile("icons/1052.png")) },
    .{ .function = 1053, .png = .of(@embedFile("icons/1053.png")) },
    .{ .function = 1054, .png = .of(@embedFile("icons/1054.png")) },
    .{ .function = 1055, .png = .of(@embedFile("icons/1055.png")) },
    .{ .function = 1056, .png = .of(@embedFile("icons/1056.png")) },
    .{ .function = 1057, .png = .of(@embedFile("icons/1057.png")) },
    .{ .function = 1058, .png = .of(@embedFile("icons/1058.png")) },
    .{ .function = 1059, .png = .of(@embedFile("icons/1059.png")) },
    .{ .function = 1060, .png = .of(@embedFile("icons/1060.png")) },
    .{ .function = 1061, .png = .of(@embedFile("icons/1061.png")) },
    .{ .function = 1062, .png = .of(@embedFile("icons/1062.png")) },
    .{ .function = 1063, .png = .of(@embedFile("icons/1063.png")) },
    .{ .function = 1064, .png = .of(@embedFile("icons/1064.png")) },
    .{ .function = 1069, .png = .of(@embedFile("icons/1069.png")) },
    .{ .function = 1070, .png = .of(@embedFile("icons/1070.png")) },
    .{ .function = 1074, .png = .of(@embedFile("icons/1074.png")) },
    .{ .function = 1075, .png = .of(@embedFile("icons/1075.png")) },
    .{ .function = 1076, .png = .of(@embedFile("icons/1076.png")) },
    .{ .function = 1077, .png = .of(@embedFile("icons/1077.png")) },
    .{ .function = 1078, .png = .of(@embedFile("icons/1078.png")) },
    .{ .function = 1080, .png = .of(@embedFile("icons/1080.png")) },
    .{ .function = 1081, .png = .of(@embedFile("icons/1081.png")) },
    .{ .function = 1082, .png = .of(@embedFile("icons/1082.png")) },
    .{ .function = 1083, .png = .of(@embedFile("icons/1083.png")) },
    .{ .function = 1086, .png = .of(@embedFile("icons/1086.png")) },
    .{ .function = 1102, .png = .of(@embedFile("icons/1102.png")) },
    .{ .function = 1103, .png = .of(@embedFile("icons/1103.png")) },
    .{ .function = 1104, .png = .of(@embedFile("icons/1104.png")) },
    .{ .function = 1105, .png = .of(@embedFile("icons/1105.png")) },
    .{ .function = 1108, .png = .of(@embedFile("icons/1108.png")) },
    .{ .function = 1110, .png = .of(@embedFile("icons/1110.png")) },
    .{ .function = 1111, .png = .of(@embedFile("icons/1111.png")) },
    .{ .function = 1112, .png = .of(@embedFile("icons/1112.png")) },
    .{ .function = 1113, .png = .of(@embedFile("icons/1113.png")) },
    .{ .function = 1114, .png = .of(@embedFile("icons/1114.png")) },
    .{ .function = 1115, .png = .of(@embedFile("icons/1115.png")) },
    .{ .function = 1116, .png = .of(@embedFile("icons/1116.png")) },
    .{ .function = 1117, .png = .of(@embedFile("icons/1117.png")) },
    .{ .function = 1118, .png = .of(@embedFile("icons/1118.png")) },
    .{ .function = 1120, .png = .of(@embedFile("icons/1120.png")) },
    .{ .function = 1124, .png = .of(@embedFile("icons/1124.png")) },
    .{ .function = 1127, .png = .of(@embedFile("icons/1127.png")) },
    .{ .function = 1127, .obj_flags = 0x00100000, .obj_flags_mask = 0x00100000, .png = .of(@embedFile("icons/1127_flag20.png")) },
    .{ .function = 1128, .png = .of(@embedFile("icons/1128.png")) },
    .{ .function = 1140, .png = .of(@embedFile("icons/1140.png")) },
    .{ .function = 1141, .png = .of(@embedFile("icons/1141.png")) },
    .{ .function = 1142, .png = .of(@embedFile("icons/1142.png")) },
    .{ .function = 1143, .png = .of(@embedFile("icons/1143.png")) },
    .{ .function = 1144, .png = .of(@embedFile("icons/1144.png")) },
    .{ .function = 1145, .png = .of(@embedFile("icons/1145.png")) },
    .{ .function = 1146, .png = .of(@embedFile("icons/1146.png")) },
    .{ .function = 1147, .png = .of(@embedFile("icons/1147.png")) },
    .{ .function = 1150, .png = .of(@embedFile("icons/1150.png")) },
    .{ .function = 1151, .png = .of(@embedFile("icons/1151.png")) },
    .{ .function = 1155, .png = .of(@embedFile("icons/1155.png")) },
    .{ .function = 1156, .png = .of(@embedFile("icons/1156.png")) },
    .{ .function = 1162, .png = .of(@embedFile("icons/1162.png")) },
    .{ .function = 1163, .png = .of(@embedFile("icons/1163.png")) },
    .{ .function = 1164, .png = .of(@embedFile("icons/1164.png")) },
    .{ .function = 1165, .png = .of(@embedFile("icons/1165.png")) },
    .{ .function = 1166, .png = .of(@embedFile("icons/1166.png")) },
    .{ .function = 1166, .obj_flags = 0x00400000, .obj_flags_mask = 0x00400000, .png = .of(@embedFile("icons/1166_convert_legacy.png")) },
    .{ .function = 1167, .png = .of(@embedFile("icons/1167.png")) },
    .{ .function = 1168, .png = .of(@embedFile("icons/1168.png")) },
    .{ .function = 1169, .png = .of(@embedFile("icons/1169.png")) },
    .{ .function = 1170, .png = .of(@embedFile("icons/1170.png")) },
    .{ .function = 1171, .png = .of(@embedFile("icons/1171.png")) },
    .{ .function = 1180, .png = .of(@embedFile("icons/1180.png")) },
    .{ .function = 1181, .png = .of(@embedFile("icons/1181.png")) },
    .{ .function = 1184, .png = .of(@embedFile("icons/1184.png")) },
    .{ .function = 1185, .png = .of(@embedFile("icons/1185.png")) },
    .{ .function = 1187, .png = .of(@embedFile("icons/1187.png")) },
    .{ .function = 1188, .png = .of(@embedFile("icons/1188.png")) },
    .{ .function = 1189, .png = .of(@embedFile("icons/1189.png")) },
    .{ .function = 1200, .png = .of(@embedFile("icons/1200.png")) },
    .{ .function = 1201, .png = .of(@embedFile("icons/1201.png")) },
    .{ .function = 1209, .png = .of(@embedFile("icons/1209.png")) },
    .{ .function = 1210, .png = .of(@embedFile("icons/1210.png")) },
    .{ .function = 1212, .png = .of(@embedFile("icons/1212.png")) },
    .{ .function = 1213, .png = .of(@embedFile("icons/1213.png")) },
    .{ .function = 1300, .png = .of(@embedFile("icons/1300.png")) },
    .{ .function = 1302, .png = .of(@embedFile("icons/1302.png")) },
    .{ .function = 1303, .png = .of(@embedFile("icons/1303.png")) },
    .{ .function = 1308, .png = .of(@embedFile("icons/1308.png")) },
    .{ .function = 1309, .png = .of(@embedFile("icons/1309.png")) },
    .{ .function = 1327, .png = .of(@embedFile("icons/1327.png")) },
    .{ .function = 1328, .png = .of(@embedFile("icons/1328.png")) },
    .{ .function = 1340, .png = .of(@embedFile("icons/1340.png")) },
    .{ .function = 1341, .png = .of(@embedFile("icons/1341.png")) },
    .{ .function = 1350, .png = .of(@embedFile("icons/1350.png")) },
    .{ .function = 1352, .png = .of(@embedFile("icons/1352.png")) },
    .{ .function = 1355, .png = .of(@embedFile("icons/1355.png")) },
    .{ .function = 1419, .png = .of(@embedFile("icons/1419.png")) },
    .{ .function = 1420, .png = .of(@embedFile("icons/1420.png")) },
    .{ .function = 1421, .png = .of(@embedFile("icons/1421.png")) },
    .{ .function = 1422, .png = .of(@embedFile("icons/1422.png")) },
    .{ .function = 1423, .png = .of(@embedFile("icons/1423.png")) },
    .{ .function = 1425, .png = .of(@embedFile("icons/1425.png")) },
    .{ .function = 1426, .png = .of(@embedFile("icons/1426.png")) },
    .{ .function = 1435, .png = .of(@embedFile("icons/1435.png")) },
    .{ .function = 1502, .png = .of(@embedFile("icons/1502.png")) },
    .{ .function = 1503, .png = .of(@embedFile("icons/1503.png")) },
    .{ .function = 1506, .png = .of(@embedFile("icons/1506.png")) },
    .{ .function = 1510, .png = .of(@embedFile("icons/1510.png")) },
    .{ .function = 1511, .png = .of(@embedFile("icons/1511.png")) },
    .{ .function = 1512, .png = .of(@embedFile("icons/1512.png")) },
    .{ .function = 1516, .png = .of(@embedFile("icons/1516.png")) },
    .{ .function = 1533, .png = .of(@embedFile("icons/1533.png")) },
    .{ .function = 1534, .png = .of(@embedFile("icons/1534.png")) },
    .{ .function = 1535, .png = .of(@embedFile("icons/1535.png")) },
    .{ .function = 1537, .png = .of(@embedFile("icons/1537.png")) },
    .{ .function = 1538, .png = .of(@embedFile("icons/1538.png")) },
    .{ .function = 1539, .png = .of(@embedFile("icons/1539.png")) },
    .{ .function = 1540, .png = .of(@embedFile("icons/1540.png")) },
    .{ .function = 1600, .png = .of(@embedFile("icons/1600.png")) },
    .{ .function = 1606, .png = .of(@embedFile("icons/1606.png")) },
    .{ .function = 1607, .png = .of(@embedFile("icons/1607.png")) },
    .{ .function = 1608, .png = .of(@embedFile("icons/1608.png")) },
    .{ .function = 1609, .png = .of(@embedFile("icons/1609.png")) },
    .{ .function = 1610, .png = .of(@embedFile("icons/1610.png")) },
    .{ .function = 1701, .png = .of(@embedFile("icons/1701.png")) },
    .{ .function = 1710, .png = .of(@embedFile("icons/1710.png")) },
    .{ .function = 1711, .png = .of(@embedFile("icons/1711.png")) },
    .{ .function = 1712, .png = .of(@embedFile("icons/1712.png")) },
    .{ .function = 1713, .png = .of(@embedFile("icons/1713.png")) },
    .{ .function = 1714, .png = .of(@embedFile("icons/1714.png")) },
    .{ .function = 1715, .png = .of(@embedFile("icons/1715.png")) },
    .{ .function = 1716, .png = .of(@embedFile("icons/1716.png")) },
    .{ .function = 1717, .png = .of(@embedFile("icons/1717.png")) },
    .{ .function = 1723, .png = .of(@embedFile("icons/1723.png")) },
    .{ .function = 1724, .png = .of(@embedFile("icons/1724.png")) },
    .{ .function = 1725, .png = .of(@embedFile("icons/1725.png")) },
    .{ .function = 1726, .png = .of(@embedFile("icons/1726.png")) },
    .{ .function = 1809, .png = .of(@embedFile("icons/1809.png")) },
    .{ .function = 1814, .png = .of(@embedFile("icons/1814.png")) },
    .{ .function = 1815, .png = .of(@embedFile("icons/1815.png")) },
    .{ .function = 1900, .png = .of(@embedFile("icons/1900.png")) },
    .{ .function = 1901, .png = .of(@embedFile("icons/1901.png")) },
    .{ .function = 1902, .png = .of(@embedFile("icons/1902.png")) },
    .{ .function = 1903, .png = .of(@embedFile("icons/1903.png")) },
    .{ .function = 1904, .png = .of(@embedFile("icons/1904.png")) },
    .{ .function = 1905, .png = .of(@embedFile("icons/1905.png")) },
    .{ .function = 1906, .png = .of(@embedFile("icons/1906.png")) },
    .{ .function = 1907, .png = .of(@embedFile("icons/1907.png")) },
    .{ .function = 1908, .png = .of(@embedFile("icons/1908.png")) },
    .{ .function = 1909, .png = .of(@embedFile("icons/1909.png")) },
    .{ .function = 1910, .png = .of(@embedFile("icons/1910.png")) },
    .{ .function = 1911, .png = .of(@embedFile("icons/1911.png")) },
    .{ .function = 1922, .png = .of(@embedFile("icons/1922.png")) },
    .{ .function = 1925, .png = .of(@embedFile("icons/1925.png")) },
    .{ .function = 1926, .png = .of(@embedFile("icons/1926.png")) },
    .{ .function = 1927, .png = .of(@embedFile("icons/1927.png")) },
    .{ .function = 1940, .png = .of(@embedFile("icons/1940.png")) },
    .{ .function = 1941, .png = .of(@embedFile("icons/1941.png")) },
    .{ .function = 1942, .png = .of(@embedFile("icons/1942.png")) },
    .{ .function = 1999, .png = .of(@embedFile("icons/1999.png")) },
    .{ .function = 2010, .png = .of(@embedFile("icons/2010.png")) },
    .{ .function = 2011, .png = .of(@embedFile("icons/2011.png")) },
    .{ .function = 2012, .png = .of(@embedFile("icons/2012.png")) },
    .{ .function = 2013, .png = .of(@embedFile("icons/2013.png")) },
    .{ .function = 2014, .png = .of(@embedFile("icons/2014.png")) },
    .{ .function = 2016, .png = .of(@embedFile("icons/2016.png")) },
    .{ .function = 2073, .png = .of(@embedFile("icons/2073.png")) },
    .{ .function = 2074, .png = .of(@embedFile("icons/2074.png")) },
    .{ .function = 2075, .png = .of(@embedFile("icons/2075.png")) },
    .{ .function = 2076, .png = .of(@embedFile("icons/2076.png")) },
    .{ .function = 2302, .png = .of(@embedFile("icons/2302.png")) },
    .{ .function = 2308, .png = .of(@embedFile("icons/2308.png")) },
    .{ .function = 2401, .png = .of(@embedFile("icons/2401.png")) },
    .{ .function = 2402, .png = .of(@embedFile("icons/2402.png")) },
    .{ .function = 2408, .png = .of(@embedFile("icons/2408.png")) },
    .{ .function = 2409, .png = .of(@embedFile("icons/2409.png")) },
    .{ .function = 2416, .png = .of(@embedFile("icons/2416.png")) },
    .{ .function = 2451, .png = .of(@embedFile("icons/2451.png")) },
    .{ .function = 2452, .png = .of(@embedFile("icons/2452.png")) },
    .{ .function = 2456, .png = .of(@embedFile("icons/2456.png")) },
    .{ .function = 2457, .png = .of(@embedFile("icons/2457.png")) },
    .{ .function = 2458, .png = .of(@embedFile("icons/2458.png")) },
    .{ .function = 3913, .png = .of(@embedFile("icons/3913.png")) },
    .{ .function = 3914, .png = .of(@embedFile("icons/3914.png")) },
    .{ .function = 3914, .obj_flags = 0x02000000, .obj_flags_mask = 0x02000000, .png = .of(@embedFile("icons/3914_flag25.png")) },
    .{ .function = 3915, .png = .of(@embedFile("icons/3915.png")) },
    .{ .function = 5560, .png = .of(@embedFile("icons/5560.png")) },
    .{ .function = 5561, .png = .of(@embedFile("icons/5561.png")) },
    .{ .function = 5566, .png = .of(@embedFile("icons/5566.png")) },
    .{ .function = 5567, .png = .of(@embedFile("icons/5567.png")) },
    .{ .function = 8000, .png = .of(@embedFile("icons/8000.png")) },
    .{ .function = 8003, .png = .of(@embedFile("icons/8003.png")) },
    .{ .function = 8010, .png = .of(@embedFile("icons/8010.png")) },
    .{ .function = 8011, .png = .of(@embedFile("icons/8011.png")) },
    .{ .function = 8012, .png = .of(@embedFile("icons/8012.png")) },
    .{ .function = 8013, .png = .of(@embedFile("icons/8013.png")) },
    .{ .function = 8015, .png = .of(@embedFile("icons/8015.png")) },
    .{ .function = 8016, .png = .of(@embedFile("icons/8016.png")) },
    .{ .function = 8017, .png = .of(@embedFile("icons/8017.png")) },
    .{ .function = 8018, .png = .of(@embedFile("icons/8018.png")) },
    .{ .function = 8050, .png = .of(@embedFile("icons/8050.png")) },
    .{ .function = 8051, .png = .of(@embedFile("icons/8051.png")) },
    .{ .function = 8052, .png = .of(@embedFile("icons/8052.png")) },
    .{ .function = 8053, .png = .of(@embedFile("icons/8053.png")) },
    .{ .function = 8055, .png = .of(@embedFile("icons/8055.png")) },
    .{ .function = 8056, .png = .of(@embedFile("icons/8056.png")) },
    .{ .function = 8062, .png = .of(@embedFile("icons/8062.png")) },
    .{ .function = 8063, .png = .of(@embedFile("icons/8063.png")) },
    .{ .function = 8065, .png = .of(@embedFile("icons/8065.png")) },
    .{ .function = 8068, .png = .of(@embedFile("icons/8068.png")) },
    .{ .function = 8070, .png = .of(@embedFile("icons/8070.png")) },
    .{ .function = 8070, .obj_flags = 0x04000000, .obj_flags_mask = 0x04000000, .png = .of(@embedFile("icons/8070_read_lines.png")) },
    .{ .function = 8073, .png = .of(@embedFile("icons/8073.png")) },
    .{ .function = 8074, .png = .of(@embedFile("icons/8074.png")) },
    .{ .function = 8076, .png = .of(@embedFile("icons/8076.png")) },
    .{ .function = 8078, .png = .of(@embedFile("icons/8078.png")) },
    .{ .function = 8080, .png = .of(@embedFile("icons/8080.png")) },
    .{ .function = 8082, .png = .of(@embedFile("icons/8082.png")) },
    .{ .function = 8083, .png = .of(@embedFile("icons/8083.png")) },
    .{ .function = 8100, .png = .of(@embedFile("icons/8100.png")) },
    .{ .function = 8101, .png = .of(@embedFile("icons/8101.png")) },
    .{ .function = 8201, .png = .of(@embedFile("icons/8201.png")) },
    .{ .function = 8202, .png = .of(@embedFile("icons/8202.png")) },
    .{ .function = 8203, .png = .of(@embedFile("icons/8203.png")) },
    .{ .function = 8204, .png = .of(@embedFile("icons/8204.png")) },
    .{ .function = 8205, .png = .of(@embedFile("icons/8205.png")) },
    .{ .function = 8206, .png = .of(@embedFile("icons/8206.png")) },
    .{ .function = 8401, .png = .of(@embedFile("icons/8401.png")) },
    .{ .function = 8402, .png = .of(@embedFile("icons/8402.png")) },
    .{ .function = 8507, .png = .of(@embedFile("icons/8507.png")) },
    .{ .function = 8509, .png = .of(@embedFile("icons/8509.png")) },
    .{ .function = 9000, .png = .of(@embedFile("icons/9000.png")) },
    .{ .function = 9003, .png = .of(@embedFile("icons/9003.png")) },
    .{ .function = 9004, .png = .of(@embedFile("icons/9004.png")) },
    .{ .function = 9005, .png = .of(@embedFile("icons/9005.png")) },
    .{ .function = 9006, .png = .of(@embedFile("icons/9006.png")) },
    .{ .function = 9101, .png = .of(@embedFile("icons/9101.png")) },
    .{ .function = 9102, .png = .of(@embedFile("icons/9102.png")) },
    .{ .function = 9103, .png = .of(@embedFile("icons/9103.png")) },
    .{ .function = 9104, .png = .of(@embedFile("icons/9104.png")) },
    .{ .function = 9105, .png = .of(@embedFile("icons/9105.png")) },
    .{ .function = 9108, .png = .of(@embedFile("icons/9108.png")) },
    .{ .function = 9109, .png = .of(@embedFile("icons/9109.png")) },
    .{ .function = 9110, .png = .of(@embedFile("icons/9110.png")) },
    .{ .function = 9111, .png = .of(@embedFile("icons/9111.png")) },
    .{ .function = 9113, .png = .of(@embedFile("icons/9113.png")) },
    .{ .function = 9114, .png = .of(@embedFile("icons/9114.png")) },
    .{ .function = 9129, .png = .of(@embedFile("icons/9129.png")) },
    .{ .function = 9130, .png = .of(@embedFile("icons/9130.png")) },
    .{ .function = 23059, .png = .of(@embedFile("icons/23059.png")) },
    .{ .function = 23063, .png = .of(@embedFile("icons/23063.png")) },
    .{ .function = 23783, .png = .of(@embedFile("icons/23783.png")) },
    .{ .function = 24000, .png = .of(@embedFile("icons/24000.png")) },
    .{ .function = 24001, .png = .of(@embedFile("icons/24001.png")) },
    .{ .function = 24002, .png = .of(@embedFile("icons/24002.png")) },
    .{ .function = 24130, .png = .of(@embedFile("icons/24130.png")) },
    .{ .function = 24201, .png = .of(@embedFile("icons/24201.png")) },
    .{ .function = 24202, .png = .of(@embedFile("icons/24202.png")) },
    .{ .function = 24206, .png = .of(@embedFile("icons/24206.png")) },
    .{ .function = 24207, .png = .of(@embedFile("icons/24207.png")) },
    .{ .function = 24208, .png = .of(@embedFile("icons/24208.png")) },
    .{ .function = 24209, .png = .of(@embedFile("icons/24209.png")) },
};

test function_icons {
    const png = @import("rsrc/png.zig");
    const zlib = @import("rsrc/zlib.zig");
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    for (function_icons, 0..) |icon, k| {
        const picture = try png.picture(std.testing.allocator, &inflater, icon.png.items(), 0xffffff);
        picture.deinit(std.testing.allocator);
        for (function_icons[0..k]) |other| {
            var a = icon;
            var b = other;
            a.png = .empty;
            b.png = .empty;
            try std.testing.expect(!std.meta.eql(a, b));
        }
    }
}

/// DRAFT: A class of node that grows whose picture LabVIEW composes of the pieces `grow_pieces` holds for it, and
/// the count of its terminal holders, first in its list, that its pieces do not draw as rows.
pub const GrowNode = struct { class: Object.Class, fixed_terminals: u8 };

pub const grow_nodes = [_]GrowNode{
    .{ .class = .array_subset, .fixed_terminals = 1 },
    .{ .class = .build_array, .fixed_terminals = 1 },
    .{ .class = .bundle, .fixed_terminals = 2 },
    .{ .class = .compound_arithmetic, .fixed_terminals = 1 },
    .{ .class = .concatenate_strings, .fixed_terminals = 1 },
    .{ .class = .delete_from_array, .fixed_terminals = 0 },
    .{ .class = .format_into_string, .fixed_terminals = 5 },
    .{ .class = .index_array, .fixed_terminals = 2 },
    .{ .class = .initialize_array, .fixed_terminals = 1 },
    .{ .class = .insert_into_array, .fixed_terminals = 0 },
    .{ .class = .merge_errors, .fixed_terminals = 1 },
    .{ .class = .replace_array_subset, .fixed_terminals = 2 },
    .{ .class = .reshape_array, .fixed_terminals = 1 },
    .{ .class = .scan_from_string, .fixed_terminals = 7 },
};

/// DRAFT: The `grow_nodes` row of `class`; null where it has none.
pub fn growNode(class: Object.Class) ?GrowNode {
    for (grow_nodes) |g| {
        if (g.class == class) return g;
    }
    return null;
}

/// DRAFT: The height of the row of each terminal of a node that grows, in pixels: the rows of its picture are the
/// sink terminal holders after its fixed ones whose area is this tall.
pub const grow_row_height = 8;

/// DRAFT: A piece of the picture LabVIEW composes for a node of a class `grow_nodes` lists, over its area filled in
/// its `icon_fills` color and under its border: the pattern of `width` and `letters`, `g` in `grow_gray`, or where `glyph` the picture `type_glyphs` gives
/// for the row's type, `left` pixels from the node's left. Where `at` is `row` it is drawn `top` pixels below the top
/// of each row whose part has the bits of its obj_flags that `part_flags_mask` holds equal to `part_flags`, whose
/// place is one of `rows`, and whose type, or with `of` that of the output listed last before it, is of `dims`; where
/// `at` is `terminal` it is drawn so in the area of each terminal holder of the node, input or output. It is drawn
/// only on a node whose obj_flags have the bits `node_flags_mask` holds equal to `node_flags`.
pub const GrowPiece = struct {
    class: Object.Class,
    at: At,
    rows: Rows = .all,
    part_flags: u32 = 0,
    part_flags_mask: u32 = 0,
    node_flags: u32 = 0,
    node_flags_mask: u32 = 0,
    dims: Dims = .any,
    of: Of = .row,
    glyph: bool = false,
    left: u8,
    top: i16 = 0,
    width: u8 = 0,
    letters: []const u8 = "",

    /// DRAFT: Where the top of a piece counts from: the node's top; the top of each row's terminal holder; the
    /// place that centers the piece in the node's height, a pixel nearer its bottom where that leaves an odd count;
    /// or the place that puts the middle row of the piece, the upper of two, on the middle row of a terminal
    /// holder's area, the lower of two.
    pub const At = enum(u8) { top, row, middle, terminal };

    /// DRAFT: The places among a node's rows: its one row, or of more its first, a row between, or its last.
    pub const Rows = packed struct(u8) {
        only: bool = false,
        first: bool = false,
        middle: bool = false,
        last: bool = false,
        _: u4 = 0,

        pub const all: Rows = .{ .only = true, .first = true, .middle = true, .last = true };
    };

    /// DRAFT: Whatever the dimensions of the type; none, as of a scalar; one or more; or one.
    pub const Dims = enum(u8) { any, scalar, array, one };

    /// DRAFT: Whose type `dims` judges: the row's terminal, or the output listed last before it.
    pub const Of = enum(u8) { row, output };
};

/// DRAFT: The color of the letter `g` of the pictures of `grow_pieces`.
pub const grow_gray = 0x666666;

/// DRAFT: `letters` with each `#` an `o`, the piece in the ink of a node's border.
fn olive(comptime letters: []const u8) []const u8 {
    comptime {
        var out = letters[0..letters.len].*;
        for (&out) |*c| {
            if (c.* == '#') c.* = 'o';
        }
        const inked = out;
        return &inked;
    }
}

/// DRAFT: The piece LabVIEW draws in the row of an input that gives the size of a dimension.
const size_piece = "#      #" ++
    "# #  # #" ++
    "########" ++
    "# #  # #" ++
    "#      #";

/// DRAFT: A piece LabVIEW draws for an array: the input of Index Array, Reshape Array and Delete From Array, and the
/// output of Insert Into Array.
const array_piece = "#########  " ++
    "#   #   #  " ++
    "#   #   ###" ++
    "#   #   # #" ++
    "######### #" ++
    "#   #   # #" ++
    "#   #   ###" ++
    "#   #   # #" ++
    "######### #" ++
    "#   #   # #" ++
    "#   #   ###" ++
    "#   #   # #" ++
    "######### #" ++
    "  #   #   #" ++
    "  #########";

/// DRAFT: The piece LabVIEW draws in the row of an index.
const index_piece = "        # " ++
    "       ###" ++
    "####    # " ++
    "#### # ## " ++
    "####      ";

/// DRAFT: The piece LabVIEW draws in the row of an index, hollow where the part of its terminal sets `unknown_16`.
const hollow_index_piece = "        # " ++
    "       ###" ++
    "####    # " ++
    "#  # # ## " ++
    "####      ";

/// DRAFT: The piece LabVIEW draws for an element.
const element_piece = "#####" ++
    "#   #" ++
    "#   #" ++
    "#   #" ++
    "#####";

/// DRAFT: The piece LabVIEW draws for several elements.
const elements_piece = "#########" ++
    "#   #   #" ++
    "#   #   #" ++
    "#   #   #" ++
    "#########";

/// DRAFT: In the order to draw them: of each class those at its top, then those of each row in the order of its
/// terminal holders, then those at its middle.
pub const grow_pieces = [_]GrowPiece{
    .{ .class = .build_array, .at = .row, .part_flags = 0x00000000, .part_flags_mask = 0x00010000, .left = 3, .top = 2, .width = 13, .letters = "ooooo        " ++
        "o   o      o " ++
        "o   o o o ooo" ++
        "o   o      o " ++
        "ooooo        " },
    .{ .class = .build_array, .at = .row, .part_flags = 0x00010000, .part_flags_mask = 0x00010000, .left = 2, .top = 2, .width = 14, .letters = "ooooooooo     " ++
        "o   o   o   o " ++
        "o o o o oo ooo" ++
        "o   o   o   o " ++
        "ooooooooo     " },
    .{ .class = .build_array, .at = .row, .rows = .{ .only = true }, .left = 20, .top = 2, .width = 9, .letters = "ooooooooo" ++
        "o       o" ++
        "o   o   o" ++
        "o       o" ++
        "ooooooooo" },
    .{ .class = .build_array, .at = .row, .rows = .{ .first = true }, .left = 17, .top = 2, .width = 12, .letters = " o ooooooooo" ++
        "o  o   o   o" ++
        "o  o   o   o" ++
        "o  o   o   o" ++
        "o  ooooooooo" ++
        "o  o   o   o" },
    .{ .class = .build_array, .at = .row, .rows = .{ .middle = true }, .left = 17, .width = 12, .letters = "o  o       o" ++
        "o  o   o   o" ++
        "o  ooooooooo" ++
        "o  o   o   o" ++
        "o  o       o" ++
        "o  o   o   o" ++
        "o  ooooooooo" ++
        "o  o   o   o" },
    .{ .class = .build_array, .at = .row, .rows = .{ .last = true }, .left = 17, .width = 12, .letters = "o  o       o" ++
        "o  o   o   o" ++
        "o  ooooooooo" ++
        "o  o   o   o" ++
        "o  o   o   o" ++
        "o  o   o   o" ++
        " o ooooooooo" },
    .{ .class = .concatenate_strings, .at = .row, .rows = .{ .only = true, .first = true }, .left = 2, .top = 1, .width = 15, .letters = "              #" ++
        "ooooooo   o   #" ++
        "o     o   oo  #" ++
        "o     o ooooo #" ++
        "o     o   oo  #" ++
        "ooooooo   o   #" ++
        "              #" },
    .{ .class = .concatenate_strings, .at = .row, .rows = .{ .middle = true }, .left = 2, .top = 1, .width = 15, .letters = "              #" ++
        "ooooooo   o   #" ++
        "o o o o   oo  #" ++
        "oo o oo ooooo #" ++
        "o o o o   oo  #" ++
        "ooooooo   o   #" ++
        "              #" },
    .{ .class = .concatenate_strings, .at = .row, .rows = .{ .last = true }, .left = 2, .top = 1, .width = 15, .letters = "              #" ++
        "ooooooo   o   #" ++
        "oo  o o   oo  #" ++
        "o  o  o ooooo #" ++
        "o o  oo   oo  #" ++
        "ooooooo   o   #" ++
        "              #" },
    .{ .class = .concatenate_strings, .at = .row, .left = 16, .width = 1, .letters = "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" },
    .{ .class = .concatenate_strings, .at = .middle, .left = 18, .width = 11, .letters = "ooooooooooo" ++
        "o  oo oo  o" ++
        "o  o oo  o " ++
        "o  oo o o  " ++
        "o  o ooo  o" ++
        "ooooooooooo" },
    .{ .class = .compound_arithmetic, .at = .row, .left = 0, .width = 13, .letters = "            #" ++
        "            #" ++
        "            #" ++
        "            #" ++
        "            #" ++
        "            #" ++
        "            #" ++
        "            #" ++
        "oooooooooooo#" },
    .{ .class = .compound_arithmetic, .at = .middle, .node_flags = 0x00000000, .node_flags_mask = 0x00070000, .left = 15, .width = 5, .letters = "  o  " ++
        "  o  " ++
        "ooooo" ++
        "  o  " ++
        "  o  " },
    .{ .class = .compound_arithmetic, .at = .middle, .node_flags = 0x00010000, .node_flags_mask = 0x00070000, .left = 15, .width = 5, .letters = "#   #" ++
        " # # " ++
        "  #  " ++
        " # # " ++
        "#   #" },
    .{ .class = .compound_arithmetic, .at = .middle, .node_flags = 0x00020000, .node_flags_mask = 0x00070000, .left = 15, .width = 5, .letters = "  #  " ++
        " ### " ++
        " # # " ++
        "## ##" ++
        "#   #" ++
        "#   #" },
    .{ .class = .compound_arithmetic, .at = .middle, .node_flags = 0x00030000, .node_flags_mask = 0x00070000, .left = 15, .width = 5, .letters = "o   o" ++
        "o   o" ++
        "oo oo" ++
        " o o " ++
        " ooo " ++
        "  o  " },
    .{ .class = .merge_errors, .at = .row, .left = 3, .top = 1, .width = 5, .letters = "ooo o" ++
        "  o o" ++
        " oo o" ++
        " o  o" ++
        "     " ++
        " o  o" },
    .{ .class = .merge_errors, .at = .middle, .left = 16, .width = 12, .letters = "   o   ooo o" ++
        "   oo    o o" ++
        "oooooo  oo o" ++
        "   oo   o  o" ++
        "   o        " ++
        "        o  o" },
    .{ .class = .bundle, .at = .row, .left = 0, .width = 16, .letters = "################" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "################" },
    .{ .class = .bundle, .at = .row, .left = 23, .width = 1, .letters = "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" ++
        "#" },
    .{ .class = .bundle, .at = .row, .glyph = true, .left = 1, .top = 1 },
    .{ .class = .bundle, .at = .middle, .left = 15, .width = 17, .letters = "#       #   o   #" ++
        "#  ooooo#   oo  #" ++
        "#oo oooo#oooooo #" ++
        "#oo oooo#ooooooo#" ++
        "#oo oooo#oooooo #" ++
        "#  ooooo#   oo  #" ++
        "#       #   o   #" },
    .{ .class = .format_into_string, .at = .top, .left = 2, .top = 2, .width = 28, .letters = "ooo       oo   o    oooooooo" ++
        "o o      o  o o     oo o o o" ++
        "oo   o   o  o o     o o o oo" ++
        "o ooooo   oo o      oo o o o" ++
        "oo   o       o oo   o o o oo" ++
        "o o         o o  o  oo o o o" ++
        "oo          o o  o  o o o oo" ++
        "ooo        o   oo   oooooooo" ++
        "                            " ++
        "                            " ++
        "                            " ++
        " o               ooo      o " ++
        " o                oo      o " ++
        " o                 o      o " ++
        "                o           " ++
        " o                        o " ++
        "              o             " },
    .{ .class = .format_into_string, .at = .row, .left = 0, .width = 16, .letters = "################" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "################" },
    .{ .class = .format_into_string, .at = .row, .glyph = true, .left = 1, .top = 1 },
    .{ .class = .scan_from_string, .at = .top, .left = 2, .top = 2, .width = 28, .letters = "########   ##   #        ###" ++
        "## # # #  #  # #          ##" ++
        "# # # ##  #  # #       # # #" ++
        "## # # #   ## #      #### ##" ++
        "# # # ##      # ##     # # #" ++
        "## # # #     # #  #       ##" ++
        "# # # ##     # #  #      # #" ++
        "########    #   ##       ###" ++
        "                            " ++
        "                            " ++
        "                            " ++
        "  #                      #  " ++
        " ###    #               ### " ++
        "  #                      #  " ++
        "###       #              ###" ++
        "                            " ++
        "            #               " ++
        "                            " ++
        "              #             " ++
        " #               #        # " ++
        " #              ##        # " ++
        " #             ###        # " ++
        "                            " ++
        " #                        # " },
    .{ .class = .scan_from_string, .at = .row, .left = 3, .top = 1, .width = 6, .letters = "  ##  " ++
        " #  # " ++
        "# ## #" ++
        "# ## #" ++
        " #  # " ++
        "  ##  " },
    .{ .class = .scan_from_string, .at = .row, .left = 16, .width = 16, .letters = "################" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "#..............#" ++
        "################" },
    .{ .class = .scan_from_string, .at = .row, .glyph = true, .left = 17, .top = 1 },
    .{ .class = .index_array, .at = .top, .left = 3, .top = 2, .width = 11, .letters = olive(array_piece) },
    .{ .class = .index_array, .at = .row, .part_flags = 0x00000000, .part_flags_mask = 0x00010000, .left = 3, .top = 2, .width = 10, .letters = olive(index_piece) },
    .{ .class = .index_array, .at = .row, .part_flags = 0x00010000, .part_flags_mask = 0x00010000, .left = 3, .top = 2, .width = 10, .letters = olive(hollow_index_piece) },
    .{ .class = .index_array, .at = .row, .rows = .{ .middle = true, .last = true }, .part_flags = 0x00200000, .part_flags_mask = 0x00600000, .left = 1, .top = 1, .width = 15, .letters = "ggggggggggggggg" },
    .{ .class = .index_array, .at = .row, .part_flags = 0x00600000, .part_flags_mask = 0x00600000, .dims = .scalar, .of = .output, .left = 20, .top = 2, .width = 5, .letters = olive(element_piece) },
    .{ .class = .index_array, .at = .row, .part_flags = 0x00200000, .part_flags_mask = 0x00600000, .dims = .scalar, .of = .output, .left = 20, .top = 6, .width = 5, .letters = element_piece },
    .{ .class = .index_array, .at = .row, .part_flags = 0x00200000, .part_flags_mask = 0x00200000, .dims = .one, .of = .output, .left = 16, .top = 2, .width = 13, .letters = "  #########  " ++
        "  o   o   o  " ++
        "  o   o   o##" ++
        "  o   o   o o" ++
        "  o###o###o o" ++
        "  o   o   o o" ++
        "  o   o   o#o" ++
        "  o   o   o o" ++
        "  o###o###o o" ++
        "    o   o   o" ++
        "    ooooooo#o" ++
        "             " ++
        "#   o        " ++
        "#            " },
    .{ .class = .insert_into_array, .at = .top, .left = 0, .top = 2, .width = 13, .letters = "  ooooooooo  " ++
        "  o   o   o  " ++
        "  o   o   ooo" ++
        "  o   o   o o" ++
        "  ooooooooo o" ++
        "  o   o   o o" ++
        "  o   o   ooo" ++
        "  o   o   o o" ++
        "  ooooooooo o" ++
        "    o   o   o" ++
        "    ooooooooo" ++
        "             " ++
        "#   #        " ++
        "#            " },
    .{ .class = .insert_into_array, .at = .top, .left = 19, .top = 2, .width = 11, .letters = olive(array_piece) },
    .{ .class = .insert_into_array, .at = .terminal, .part_flags = 0x00000000, .part_flags_mask = 0x00070001, .left = 3, .width = 10, .letters = olive(index_piece) },
    .{ .class = .insert_into_array, .at = .terminal, .part_flags = 0x00010000, .part_flags_mask = 0x00070001, .left = 3, .width = 10, .letters = hollow_index_piece },
    .{ .class = .insert_into_array, .at = .terminal, .part_flags = 0x00040000, .part_flags_mask = 0x00060001, .dims = .scalar, .left = 4, .width = 5, .letters = olive(element_piece) },
    .{ .class = .insert_into_array, .at = .terminal, .part_flags = 0x00040000, .part_flags_mask = 0x00060001, .dims = .array, .left = 3, .width = 9, .letters = elements_piece },
    .{ .class = .delete_from_array, .at = .top, .left = 3, .top = 2, .width = 11, .letters = olive(array_piece) },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00000001, .part_flags_mask = 0x00040001, .left = 16, .width = 13, .letters = "  #########  " ++
        "  o   o   o  " ++
        "  o   o   o##" ++
        "  o   o   o o" ++
        "  o###o###o o" ++
        "  o   o   o o" ++
        "  o   o   o#o" ++
        "  o   o   o o" ++
        "  o###o###o o" ++
        "    o   o   o" ++
        "    o###o###o" ++
        "             " ++
        "#   #        " ++
        "#            " },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00040001, .part_flags_mask = 0x00040001, .dims = .scalar, .left = 20, .width = 5, .letters = element_piece },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00040001, .part_flags_mask = 0x00040001, .dims = .array, .left = 19, .width = 9, .letters = olive(elements_piece) },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00040000, .part_flags_mask = 0x00060001, .left = 2, .width = 8, .letters = olive(size_piece) },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00000000, .part_flags_mask = 0x00070001, .left = 3, .width = 10, .letters = olive(index_piece) },
    .{ .class = .delete_from_array, .at = .terminal, .part_flags = 0x00010000, .part_flags_mask = 0x00070001, .left = 3, .width = 10, .letters = hollow_index_piece },
    .{ .class = .replace_array_subset, .at = .top, .left = 2, .top = 2, .width = 28, .letters = "ooooooooo        ooooooooo  " ++
        "o   o   o        o   o   o  " ++
        "o   o   ooo      o   o   ooo" ++
        "o   o   o o      o   o   o o" ++
        "ooooooooo o      ooooooooo o" ++
        "o   o   o o      oo oo   o o" ++
        "o   o   ooo      o o o   ooo" ++
        "o   o   o o   o  oo oo   o o" ++
        "ooooooooo o oooo ooooooooo o" ++
        "o   o   o o   o  o   o   o o" ++
        "o   o   ooo      o   o   ooo" ++
        "o   o   o o      o   o   o o" ++
        "ooooooooo o      ooooooooo o" ++
        "  o   o   o        o   o   o" ++
        "  #########        ooooooooo" },
    .{ .class = .replace_array_subset, .at = .row, .rows = .{ .middle = true, .last = true }, .part_flags = 0x00200000, .part_flags_mask = 0x00240000, .left = 1, .top = 1, .width = 15, .letters = "ggggggggggggggg" },
    .{ .class = .replace_array_subset, .at = .row, .part_flags = 0x00000000, .part_flags_mask = 0x00050000, .left = 3, .top = 2, .width = 10, .letters = olive(index_piece) },
    .{ .class = .replace_array_subset, .at = .row, .part_flags = 0x00010000, .part_flags_mask = 0x00050000, .left = 3, .top = 2, .width = 10, .letters = hollow_index_piece },
    .{ .class = .replace_array_subset, .at = .row, .part_flags = 0x00040000, .part_flags_mask = 0x00040000, .dims = .scalar, .left = 4, .top = 1, .width = 5, .letters = olive(element_piece) },
    .{ .class = .replace_array_subset, .at = .row, .part_flags = 0x00040000, .part_flags_mask = 0x00040000, .dims = .array, .left = 3, .top = 1, .width = 9, .letters = elements_piece },
    .{ .class = .initialize_array, .at = .top, .left = 2, .top = 8, .width = 12, .letters = "ooooo    o  " ++
        "o   o    oo " ++
        "o o o o oooo" ++
        "o   o    oo " ++
        "ooooo    o  " },
    .{ .class = .initialize_array, .at = .row, .left = 2, .top = 2, .width = 8, .letters = olive(size_piece) },
    .{ .class = .initialize_array, .at = .middle, .left = 16, .width = 14, .letters = "   o ooooooooo" ++
        "  o  o   o   o" ++
        "  o  o o o o o" ++
        "  o  o   o   o" ++
        "  o  ooooooooo" ++
        "  o  o   o   o" ++
        "  o  o o o o o" ++
        "  o  o   o   o" ++
        " oo  ooooooooo" ++
        "  o  o   o   o" ++
        "  o  o o o o o" ++
        "  o  o   o   o" ++
        "  o  ooooooooo" ++
        "  o  o   o   o" ++
        "  o  o o o o o" ++
        "  o  o   o   o" ++
        "   o ooooooooo" },
    .{ .class = .reshape_array, .at = .top, .left = 3, .top = 2, .width = 11, .letters = array_piece },
    .{ .class = .reshape_array, .at = .row, .left = 2, .top = 2, .width = 8, .letters = size_piece },
    .{ .class = .reshape_array, .at = .middle, .left = 23, .width = 5, .letters = "#####" ++
        "#   #" ++
        "#   #" ++
        "#   #" ++
        "#####" ++
        "#   #" ++
        "#   #" ++
        "#   #" ++
        "#####" ++
        "#   #" ++
        "#   #" ++
        "#   #" ++
        "#####" ++
        "#   #" ++
        "#   #" ++
        "#   #" ++
        "#####" },
    .{ .class = .array_subset, .at = .top, .left = 2, .top = 2, .width = 28, .letters = "#########                   " ++
        "#   #   #                   " ++
        "#   #   ###                 " ++
        "#   #   # #                 " ++
        "######### #      #########  " ++
        "#   #   # #      #   #   #  " ++
        "# # # # ###      # # # # ###" ++
        "#   #   # #   #  #   #   # #" ++
        "######### # #### ######### #" ++
        "#   #   # #   #  #   #   # #" ++
        "# # # # ###      # # # # ###" ++
        "#   #   # #      #   #   # #" ++
        "######### #      ######### #" ++
        "  #   #   #        #   #   #" ++
        "  #########        #########" },
    .{ .class = .array_subset, .at = .row, .part_flags = 0x00000000, .part_flags_mask = 0x00020000, .left = 2, .top = 2, .width = 11, .letters = "         # " ++
        "        ###" ++
        "###      # " ++
        "### # # ## " ++
        "###        " },
    .{ .class = .array_subset, .at = .row, .part_flags = 0x00020000, .part_flags_mask = 0x00020000, .left = 2, .top = 2, .width = 8, .letters = size_piece },
};

/// DRAFT: The picture LabVIEW draws in the row of an input of a node that grows for a value of type code `code`
/// that `type_colors` colors as `ink`, or of an array of `dims` dimensions whatever its element: `width`
/// columns and `height` rows of letters, `g` in the color of the type.
pub const TypeGlyph = struct {
    code: TypeCode,
    ink: Ink,
    dims: u8 = 0,
    letters: []const u8,

    pub const width = 14;
    pub const height = 7;
};

const enum_glyph = "              " ++
    "     g  g     " ++
    "    gg  gg    " ++
    "   ggg  ggg   " ++
    "    gg  gg    " ++
    "     g  g     " ++
    "              ";

const cluster_glyph = "              " ++
    "ggggg ggg  gg " ++
    "g   g      gg " ++
    "ggggg         " ++
    "     gggg  ggg" ++
    " gg  gggg  g g" ++
    " gg  gggg  ggg";

pub const type_glyphs = [_]TypeGlyph{
    .{ .code = .i8, .ink = .integer, .letters = "              " ++
        "  ggg   ggg   " ++
        "   g    g g   " ++
        "   g    ggg   " ++
        "   g    g g   " ++
        "  ggg   ggg   " ++
        "              " },
    .{ .code = .i16, .ink = .integer, .letters = "              " ++
        "  ggg  g g    " ++
        "   g   g g    " ++
        "   g   g ggg  " ++
        "   g   g g g  " ++
        "  ggg  g ggg  " ++
        "              " },
    .{ .code = .i32, .ink = .integer, .letters = "              " ++
        "  ggg  gg gg  " ++
        "   g    g  g  " ++
        "   g   gg gg  " ++
        "   g    g g   " ++
        "  ggg  gg gg  " ++
        "              " },
    .{ .code = .u8, .ink = .integer, .letters = "              " ++
        "   g  g ggg   " ++
        "   g  g g g   " ++
        "   g  g ggg   " ++
        "   g  g g g   " ++
        "    gg  ggg   " ++
        "              " },
    .{ .code = .u32, .ink = .integer, .letters = "              " ++
        "  g  g gg gg  " ++
        "  g  g  g  g  " ++
        "  g  g gg gg  " ++
        "  g  g  g g   " ++
        "   gg  gg gg  " ++
        "              " },
    .{ .code = .u64, .ink = .integer, .letters = "              " ++
        " g  g g   g g " ++
        " g  g g   g g " ++
        " g  g ggg ggg " ++
        " g  g g g   g " ++
        "  gg  ggg   g " ++
        "              " },
    .{ .code = .u16, .ink = .integer, .letters = "              " ++
        "  g  g g g    " ++
        "  g  g g g    " ++
        "  g  g g ggg  " ++
        "  g  g g g g  " ++
        "   gg  g ggg  " ++
        "              " },
    .{ .code = .dbl, .ink = .float, .letters = "              " ++
        " ggg  ggg  g  " ++
        " g  g g  g g  " ++
        " g  g ggg  g  " ++
        " g  g g  g g  " ++
        " ggg  ggg  ggg" ++
        "              " },
    .{ .code = .sgl, .ink = .float, .letters = "              " ++
        "  gg   gg  g  " ++
        " g    g    g  " ++
        "  gg  g gg g  " ++
        "    g g  g g  " ++
        " ggg   gg  ggg" ++
        "              " },
    .{ .code = .ext, .ink = .float, .letters = "              " ++
        " gggg g g ggg " ++
        " g    g g  g  " ++
        " ggg   g   g  " ++
        " g    g g  g  " ++
        " gggg g g  g  " ++
        "              " },
    .{ .code = .enum_u8, .ink = .integer, .letters = enum_glyph },
    .{ .code = .enum_u16, .ink = .integer, .letters = enum_glyph },
    .{ .code = .enum_u32, .ink = .integer, .letters = enum_glyph },
    .{ .code = .boolean, .ink = .boolean, .letters = "              " ++
        " ggggg  gggg  " ++
        "   g    g     " ++
        "   g    ggg   " ++
        "   g    g     " ++
        "   g    g     " ++
        "              " },
    .{ .code = .string, .ink = .string, .letters = "              " ++
        " gg  g        " ++
        "   g ggg   gg " ++
        " ggg g  g g   " ++
        "g  g g  g g   " ++
        " ggg ggg   gg " ++
        "              " },
    .{ .code = .path, .ink = .path, .letters = "              " ++
        "   ggg        " ++
        "   g g        " ++
        "   gggggggg   " ++
        "        g g   " ++
        "        ggg   " ++
        "              " },
    .{ .code = .cluster, .ink = .numeric_cluster, .letters = "              " ++
        " ggggg ggg ggg" ++
        " g   g g g    " ++
        " ggggg g g ggg" ++
        "       g g g g" ++
        "  ggg  ggg ggg" ++
        "              " },
    .{ .code = .cluster, .ink = .cluster, .letters = cluster_glyph },
    .{ .code = .cluster, .ink = .error_cluster, .letters = cluster_glyph },
    .{ .code = .tag, .ink = .tag, .letters = "              " ++
        " ggg   g  g   " ++
        "  g    g g g  " ++
        "  g   g  g g  " ++
        "  g  g   g g  " ++
        " ggg g    g   " ++
        "              " },
    .{ .code = .variant, .ink = .variant, .letters = "              " ++
        "    ggggg     " ++
        "    g   g     " ++
        "   gg   gg    " ++
        "    g   g     " ++
        "    ggggg     " ++
        "              " },
    .{ .code = .refnum, .ink = .refnum, .letters = "              " ++
        "    ggg       " ++
        "    g gg      " ++
        "    g ggg     " ++
        "    g   g     " ++
        "    ggggg     " ++
        "              " },
    .{ .code = .measure_data, .ink = .time_stamp, .letters = "   ggggggg    " ++
        "    g   g     " ++
        "     g g      " ++
        "     ggg      " ++
        "    ggggg     " ++
        "   ggggggg    " ++
        "   ggggggg    " },
    .{ .code = .array, .ink = .none, .dims = 1, .letters = "              " ++
        "              " ++
        "   ggg  ggg   " ++
        "   g      g   " ++
        "   g      g   " ++
        "   ggg  ggg   " ++
        "              " },
    .{ .code = .array, .ink = .none, .dims = 2, .letters = "              " ++
        "              " ++
        "   ggg  ggg   " ++
        "   gg    gg   " ++
        "   gg    gg   " ++
        "   ggg  ggg   " ++
        "              " },
};

test grow_pieces {
    for (grow_pieces) |p| {
        try std.testing.expect(growNode(p.class) != null);
        try std.testing.expectEqual(p.glyph, p.letters.len == 0);
    }
    for (type_glyphs) |g| try std.testing.expectEqual(TypeGlyph.width * TypeGlyph.height, g.letters.len);
}

pub const control_icon_at = 4;

/// DRAFT: The glyph LabVIEW draws for an icon constant whose frame part is drawn with LabVIEW's own image `image`: rows
/// of `width` letters over the box inside the constant's frame, `g` in the foreground color of its chrome part.
pub const IconConstant = struct { image: i32, width: u8, letters: []const u8 };

pub const icon_constants = [_]IconConstant{
    .{ .image = -8000, .width = 12, .letters = "            " ++
        "        ggg " ++
        "     g  g g " ++
        "    gg  g g " ++
        "   g g  g g " ++
        "  g  gggg g " ++
        " g        g " ++
        "  g  gggggg " ++
        "   g g      " ++
        "    gg      " ++
        "     g      " ++
        "            " },
    .{ .image = -8001, .width = 12, .letters = "            " ++
        "     ggg    " ++
        "     g g    " ++
        "     g g    " ++
        "     g g    " ++
        "     g g    " ++
        "  gggg gggg " ++
        "   g     g  " ++
        "    g   g   " ++
        "     g g    " ++
        "      g     " ++
        "            " },
    .{ .image = -8003, .width = 14, .letters = "              " ++
        " gg gg  gg gg " ++
        " gg gg  gg gg " ++
        " g  g    g  g " ++
        "  g  g  g  g  " ++
        "              " ++
        "              " ++
        "              " ++
        "              " ++
        "              " ++
        "              " ++
        "              " },
    .{ .image = -8004, .width = 12, .letters = "            " ++
        "            " ++
        "         g  " ++
        "   gggggg   " ++
        "  g g  g    " ++
        "    g  g    " ++
        "    g  g    " ++
        "    g  g    " ++
        "    g  g    " ++
        "            " ++
        "            " ++
        "            " },
    .{ .image = -8024, .width = 13, .letters = "             " ++
        "             " ++
        "  ggg     g  " ++
        "  g g    g   " ++
        "  ggg   g    " ++
        "     g g     " ++
        "      g      " ++
        "     g g     " ++
        "    g   ggg  " ++
        "   g    g g  " ++
        "  g     ggg  " ++
        "             " ++
        "             " },
    .{ .image = -8025, .width = 12, .letters = "            " ++
        "  gg      g " ++
        "  gg     g  " ++
        "  gg    g   " ++
        "gggggg g    " ++
        " gggg g  gg " ++
        "  gg g g gg " ++
        "    g gg gg " ++
        "   g gggggg " ++
        "  g  gggggg " ++
        " g    gg    " ++
        "       g    " },
    .{ .image = -8026, .width = 14, .letters = "              " ++
        "              " ++
        "   ggggg   g  " ++
        "   g   gg g   " ++
        "   g   g g    " ++
        "   g   gggg   " ++
        "   g   g  g   " ++
        "   g  g   g   " ++
        "   g g    g   " ++
        "   gg     g   " ++
        "   g      g   " ++
        "  ggggggggg   " ++
        " g            " ++
        "              " },
};

/// DRAFT: The picture LabVIEW draws inside a panel terminal shown as the icon of its control, for a control of `class`
/// that is an indicator where `indicator` says and whose annex names one of `rsrc_ids`. A PNG file, 30 pixels square.
pub const ControlIcon = struct { class: Object.Class, indicator: bool, rsrc_ids: []const i32, png: Bytes };

pub const control_icons = [_]ControlIcon{
    .{ .class = .array, .indicator = false, .rsrc_ids = &.{21608}, .png = .of(@embedFile("icons/array_control_21608.png")) },
    .{ .class = .array, .indicator = true, .rsrc_ids = &.{ 21608, 3300 }, .png = .of(@embedFile("icons/array_indicator_21608.png")) },
    .{ .class = .cluster, .indicator = false, .rsrc_ids = &.{ 21607, 3400 }, .png = .of(@embedFile("icons/cluster_control_21607.png")) },
    .{ .class = .cluster, .indicator = true, .rsrc_ids = &.{ 21607, 3400 }, .png = .of(@embedFile("icons/cluster_indicator_21607.png")) },
    .{ .class = .image, .indicator = true, .rsrc_ids = &.{21820}, .png = .of(@embedFile("icons/image_indicator_21820.png")) },
    .{ .class = .numeric, .indicator = false, .rsrc_ids = &.{21003}, .png = .of(@embedFile("icons/numeric_control_21003.png")) },
    .{ .class = .numeric, .indicator = true, .rsrc_ids = &.{ 21003, 21004 }, .png = .of(@embedFile("icons/numeric_indicator_21003.png")) },
    .{ .class = .path, .indicator = false, .rsrc_ids = &.{21730}, .png = .of(@embedFile("icons/path_control_21730.png")) },
    .{ .class = .string, .indicator = false, .rsrc_ids = &.{21701}, .png = .of(@embedFile("icons/string_control_21701.png")) },
    .{ .class = .string, .indicator = true, .rsrc_ids = &.{ 21701, 21702 }, .png = .of(@embedFile("icons/string_indicator_21701.png")) },
    .{ .class = .string, .indicator = true, .rsrc_ids = &.{3200}, .png = .of(@embedFile("icons/string_indicator_3200.png")) },
    .{ .class = .numeric, .indicator = true, .rsrc_ids = &.{32707}, .png = .of(@embedFile("icons/numeric_indicator_32707.png")) },
    .{ .class = .object_refnum, .indicator = false, .rsrc_ids = &.{3457}, .png = .of(@embedFile("icons/object_refnum_control_3457.png")) },
    .{ .class = .tree_control, .indicator = false, .rsrc_ids = &.{21793}, .png = .of(@embedFile("icons/tree_control_control_21793.png")) },
    .{ .class = .combo_box, .indicator = false, .rsrc_ids = &.{21604}, .png = .of(@embedFile("icons/combo_box_control_21604.png")) },
    .{ .class = .io_name, .indicator = false, .rsrc_ids = &.{21777}, .png = .of(@embedFile("icons/io_name_control_21777.png")) },
    .{ .class = .boolean, .indicator = true, .rsrc_ids = &.{21012}, .png = .of(@embedFile("icons/boolean_indicator_21012.png")) },
    .{ .class = .boolean, .indicator = false, .rsrc_ids = &.{21001}, .png = .of(@embedFile("icons/boolean_control_21001.png")) },
    .{ .class = .boolean, .indicator = false, .rsrc_ids = &.{21738}, .png = .of(@embedFile("icons/boolean_control_21738.png")) },
    .{ .class = .slide, .indicator = false, .rsrc_ids = &.{21017}, .png = .of(@embedFile("icons/slide_control_21017.png")) },
    .{ .class = .slide, .indicator = false, .rsrc_ids = &.{21101}, .png = .of(@embedFile("icons/slide_control_21101.png")) },
    .{ .class = .numeric, .indicator = true, .rsrc_ids = &.{3000}, .png = .of(@embedFile("icons/numeric_indicator_3000.png")) },
    .{ .class = .numeric, .indicator = true, .rsrc_ids = &.{21919}, .png = .of(@embedFile("icons/numeric_indicator_21919.png")) },
    .{ .class = .path, .indicator = true, .rsrc_ids = &.{ 21730, 21731 }, .png = .of(@embedFile("icons/path_indicator_21730.png")) },
    .{ .class = .boolean, .indicator = false, .rsrc_ids = &.{21013}, .png = .of(@embedFile("icons/boolean_control_21013.png")) },
    .{ .class = .enum_ring, .indicator = false, .rsrc_ids = &.{21605}, .png = .of(@embedFile("icons/enum_ring_control_21605.png")) },
    .{ .class = .boolean, .indicator = false, .rsrc_ids = &.{21230}, .png = .of(@embedFile("icons/boolean_control_21230.png")) },
    .{ .class = .boolean, .indicator = false, .rsrc_ids = &.{3130}, .png = .of(@embedFile("icons/boolean_control_3130.png")) },
    .{ .class = .graph, .indicator = true, .rsrc_ids = &.{21703}, .png = .of(@embedFile("icons/graph_indicator_21703.png")) },
    .{ .class = .graph, .indicator = true, .rsrc_ids = &.{21716}, .png = .of(@embedFile("icons/graph_indicator_21716.png")) },
    .{ .class = .graph, .indicator = true, .rsrc_ids = &.{21717}, .png = .of(@embedFile("icons/graph_indicator_21717.png")) },
    .{ .class = .listbox, .indicator = false, .rsrc_ids = &.{21791}, .png = .of(@embedFile("icons/listbox_control_21791.png")) },
    .{ .class = .listbox, .indicator = false, .rsrc_ids = &.{21792}, .png = .of(@embedFile("icons/listbox_control_21792.png")) },
    .{ .class = .refnum, .indicator = false, .rsrc_ids = &.{3408}, .png = .of(@embedFile("icons/refnum_control_3408.png")) },
    .{ .class = .refnum, .indicator = true, .rsrc_ids = &.{3408}, .png = .of(@embedFile("icons/refnum_indicator_3408.png")) },
    .{ .class = .refnum, .indicator = false, .rsrc_ids = &.{3412}, .png = .of(@embedFile("icons/refnum_control_3412.png")) },
    .{ .class = .refnum, .indicator = false, .rsrc_ids = &.{3477}, .png = .of(@embedFile("icons/refnum_control_3477.png")) },
    .{ .class = .refnum, .indicator = true, .rsrc_ids = &.{3477}, .png = .of(@embedFile("icons/refnum_indicator_3477.png")) },
    .{ .class = .refnum, .indicator = false, .rsrc_ids = &.{21737}, .png = .of(@embedFile("icons/refnum_control_21737.png")) },
};

// TODO: a line or an arrow whose area is wider across runs from corner to corner; which corners, and which end of an
// arrow holds its head where it runs up or left, are not established.
/// DRAFT: How LabVIEW draws a decoration of a block diagram that it draws with its own image `image`, in its look.
pub const Decoration = struct {
    image: i32,
    look: Look,

    /// DRAFT: A look of a decoration: `rings`, one pixel each inward from its edges, in its foreground, its background
    /// and its foreground; a `line` across an area `across` pixels across, filled in its foreground; or an `arrow` in
    /// its foreground along an area `across` pixels across, its shaft `shaft` pixels thick through its middle and its
    /// head at its right or bottom end as wide as each width of `head` in turn toward its tip.
    pub const Look = union(enum) {
        rings,
        line: struct { across: u8 },
        arrow: struct { across: u8, shaft: u8, head: []const u8 },
    };
};

pub const decorations = [_]Decoration{
    .{ .image = -35, .look = .rings },
    .{ .image = -235, .look = .{ .line = .{ .across = 3 } } },
    .{ .image = -502, .look = .{ .arrow = .{ .across = 9, .shaft = 3, .head = &.{ 9, 9, 7, 7, 7, 5, 5, 5, 3, 3, 3, 1, 1 } } } },
};

/// DRAFT: How LabVIEW draws a node of `class` that shows a glyph and a name in a box: a local or global variable,
/// which `global` and `writes` tell apart, a shared variable, or a VI Server Reference. Inside a border `border`
/// pixels thick in the color of a terminal of its type, filled in its `icon_fills` color, it draws where `inner_left`
/// is not 0 a box `inner_left` pixels in from its sides and `inner_top` from its top and bottom in its border color,
/// its glyph `png`, `glyph_left` pixels in and centered in its height, its name from the glyph to `name_right`
/// pixels from its right, where `error_mark_inset` is not 0 the pattern of an error cluster in the color of its
/// terminals that many pixels in from its bottom corners, and where `arrow` says, `arrow_inset` pixels in, the arrow
/// `arrow_pattern` in its border color, centered on the attach of its terminal, a pixel nearer the top.
pub const GlyphNode = struct {
    class: Object.Class,
    writes: bool,
    global: bool,
    border: u8,
    inner_left: u8 = 0,
    inner_top: u8 = 0,
    png: Bytes,
    glyph_left: u8,
    name_right: u8,
    error_mark_inset: u8 = 0,
    arrow: Arrow,
    arrow_inset: u8,
    arrow_pattern: Pattern.Role = .variable_arrow,

    /// DRAFT: The side of the node its arrow lies at, or none where it draws no arrow.
    pub const Arrow = enum(u8) { none, left, right };
};

const reference_glyph: Bytes = .of(@embedFile("icons/vi_server_reference.png"));
const local_glyph: Bytes = .of(@embedFile("icons/local_variable.png"));
const global_glyph: Bytes = .of(@embedFile("icons/global_variable.png"));
const shared_glyph: Bytes = .of(@embedFile("icons/shared_variable.png"));

pub const glyph_nodes = [_]GlyphNode{
    .{ .class = .vi_server_reference, .writes = false, .global = false, .border = 2, .png = reference_glyph, .glyph_left = 4, .name_right = 2, .arrow = .none, .arrow_inset = 0 },
    .{ .class = .variable, .writes = false, .global = false, .border = 2, .png = local_glyph, .glyph_left = 5, .name_right = 9, .arrow = .right, .arrow_inset = 4 },
    .{ .class = .variable, .writes = false, .global = true, .border = 2, .png = global_glyph, .glyph_left = 5, .name_right = 9, .arrow = .right, .arrow_inset = 4 },
    .{ .class = .variable, .writes = true, .global = false, .border = 1, .png = local_glyph, .glyph_left = 11, .name_right = 1, .arrow = .left, .arrow_inset = 5 },
    .{ .class = .variable, .writes = true, .global = true, .border = 1, .png = global_glyph, .glyph_left = 11, .name_right = 1, .arrow = .left, .arrow_inset = 5 },
    .{ .class = .shared_variable, .writes = false, .global = false, .border = 2, .inner_left = 11, .inner_top = 3, .png = shared_glyph, .glyph_left = 15, .name_right = 12, .error_mark_inset = 4, .arrow = .right, .arrow_inset = 4, .arrow_pattern = .shared_variable_arrow },
    .{ .class = .shared_variable, .writes = true, .global = false, .border = 1, .inner_left = 11, .inner_top = 3, .png = shared_glyph, .glyph_left = 15, .name_right = 12, .error_mark_inset = 4, .arrow = .left, .arrow_inset = 4, .arrow_pattern = .shared_variable_arrow },
};

/// DRAFT: The box LabVIEW draws over the top edge of a script node of `class`, which no stored field gives: `width` by
/// `height`, its top on the node's top edge and centered across the node, framed in black and filled white around
/// `title`.
pub const TextNodeTitle = struct {
    class: Object.Class,
    title: []const u8,
    width: u8,
    height: u8,
};

pub const text_node_titles = [_]TextNodeTitle{
    .{ .class = .matlab_script_node, .title = "MATLAB script", .width = 86, .height = 19 },
};

/// DRAFT: The title `text_node_titles` gives a script node of `class`, if any.
pub fn textNodeTitle(class: Object.Class) ?TextNodeTitle {
    for (text_node_titles) |t| if (t.class == class) return t;
    return null;
}

/// DRAFT: The box LabVIEW draws a constant of a LabVIEW class as, `width` by `height`, transparent outside it and
/// over the 32 pixel square `icon_left` and `icon_top` in from its top left where it draws the class's icon. A PNG file.
pub const ClassConstantFrame = struct { width: u8, height: u8, icon_left: u8, icon_top: u8, png: Bytes };

// TODO: every class constant judged belongs to a class drawn in the default pens; whether a class that stores pens of its own draws the box in them is not established.
pub const class_constant_frame: ClassConstantFrame = .{ .width = 48, .height = 48, .icon_left = 4, .icon_top = 12, .png = .of(@embedFile("icons/class_constant_frame.png")) };

/// DRAFT: Every picture held as a PNG file that a paint row draws whole: those of `control_icons`, then those of
/// `glyph_nodes`, each in the order of its table, then `class_constant_frame`, then the other forms of function icons.
pub const pictures = blk: {
    var out: [control_icons.len + glyph_nodes.len + 1 + earlier_icons.len]Bytes = undefined;
    for (control_icons, 0..) |x, k| out[k] = x.png;
    for (glyph_nodes, control_icons.len..) |x, k| out[k] = x.png;
    out[class_constant_picture] = class_constant_frame.png;
    for (earlier_icons, class_constant_picture + 1..) |x, k| out[k] = x;
    break :blk out;
};

/// DRAFT: The place of `class_constant_frame` in `pictures`.
pub const class_constant_picture = control_icons.len + glyph_nodes.len;

/// DRAFT: The long name LabVIEW gives the VI Server class it numbers `id`: the name a VI Server Reference to a
/// control of the class shows, and that a property or invoke node showing long names stores, where a short name
/// is stored otherwise.
pub const ViServerClass = struct { id: u16, name: []const u8 };

pub const vi_server_classes = [_]ViServerClass{
    .{ .id = 0x01, .name = "Application" },
    .{ .id = 0x02, .name = "VI" },
    .{ .id = 0x06, .name = "Control" },
    .{ .id = 0x08, .name = "Boolean" },
    .{ .id = 0x0c, .name = "ListBox" },
    .{ .id = 0x0e, .name = "Array" },
    .{ .id = 0x11, .name = "Numeric" },
    .{ .id = 0x12, .name = "Digital" },
    .{ .id = 0x18, .name = "WaveformGraph" },
    .{ .id = 0x1b, .name = "String" },
    .{ .id = 0x1e, .name = "Cluster" },
    .{ .id = 0x1f, .name = "Panel" },
    .{ .id = 0x20, .name = "Knob" },
    .{ .id = 0x23, .name = "Enum" },
    .{ .id = 0x41, .name = "SubPanel" },
    .{ .id = 0x42, .name = "TreeControl" },
    .{ .id = 0x47, .name = "ImageControl" },
    .{ .id = 0x49, .name = "Project" },
    .{ .id = 0x50, .name = "Library" },
    .{ .id = 0x53, .name = "XYGraph" },
    .{ .id = 0x55, .name = "LVClassLibrary" },
    .{ .id = 0x5c, .name = "MixedSignalGraph" },
    .{ .id = 0x4018, .name = "CaseStructure" },
    .{ .id = 0x4027, .name = "TopLevelDiagram" },
};

/// DRAFT: The name `catalog.vi_server_classes` gives the VI Server class `id`; null where it gives none.
pub fn viServerClass(id: u16) ?[]const u8 {
    for (vi_server_classes) |c| {
        if (c.id == id) return c.name;
    }
    return null;
}

/// DRAFT: A picture of letters a paint row draws over its rect, repeated from its `origin`, or
/// where `unstored_phase` from a point of each picture the file does not store: rows of `width` letters, `#` black,
/// `k` the gray 0x111111, `o` the dark olive gray `node_border`, `.` white, `r` red, `g` in the color of the row, `m` and `l` in that color taken the
/// tones `pattern_mid_tone` and `pattern_light_tone` of the way to white, and ` ` leaving the pixel.
pub const Pattern = struct {
    width: u8,
    letters: []const u8,
    /// DRAFT: one row of letters, each row of pixels below another taking it from a column further right
    slant: bool = false,
    /// DRAFT: repeated from the heap's origin moved by a phase that no stored field gives, one for each picture and
    /// the same for every such pattern and for the dots of a boolean wire
    unstored_phase: bool = false,

    /// DRAFT: The patterns drawn by name rather than chosen from a table of facts, each named for the part of a
    /// structure, node, terminal or constant it draws.
    pub const Role = enum(u8) { film_band, film_holes, film_hole_end, film_left, film_right, film_cap, strip_reference, strip_error, strip_library, strip_property, strip_method, strip_event, reference_read, reference_write, by_name_input, by_name_output, by_name_waveform, by_name_digital_waveform, by_name_digital_data, for_fold, while_top_left, while_top_left_edge, while_top_right, while_bottom_left, while_arrow, short_while_arrow, hatch, error_hatch, case_insensitive, selector_left, selector_down, selector_right, event_stripes, cluster, index_up, index_down, radix_decimal, radix_hex, radix_binary, path, boolean_false, boolean_true, ring_arrows, type_definition_corner, arrow, pointed_arrow, invoke_arrow, pointed_invoke_arrow, expanded_arrow, variable_arrow, shared_variable_arrow, broken_cross, wire_stripe, wire_checker, wire_sparse, wire_zigzag, wire_dashed, wire_weave, tunnel_condition, tunnel_brackets, tunnel_bars, tunnel_default, tunnel_linked_input, tunnel_linked_output, shift_left_arrow, shift_right_arrow, selector_question, io_name, backslash, vi_server_refnum, earlier_merge_errors_row, earlier_merge_errors_middle, none };

    /// DRAFT: The letter of `p` a pixel `dx` columns right of and `dy` rows below the point it repeats from takes.
    pub fn letterAt(p: Pattern, dx: i64, dy: i64) u8 {
        const w: i64 = p.width;
        if (p.slant) return p.letters[@intCast(@mod(dx + dy, w))];
        return p.letters[@intCast(@mod(dy, p.height()) * w + @mod(dx, w))];
    }

    /// DRAFT: The count of the rows of letters of `p`.
    pub fn height(p: Pattern) i16 {
        return @intCast(p.letters.len / p.width);
    }
};

/// DRAFT: A share of the way from a color to white, `part` of `whole`, by which each channel is taken toward it,
/// rounded down.
pub const Tone = extern struct { part: u32, whole: u32 };

// TODO: pictures draw the green of 0x993300 taken this tone as 0x6f in most pictures and 0x70 in others; no share
// gives both, and which a stored value tells apart is not established.
pub const pattern_mid_tone: Tone = .{ .part = 3, .whole = 10 };
pub const pattern_light_tone: Tone = .{ .part = 179, .whole = 256 };

/// DRAFT: Every pattern a paint row draws: those of each role in its order, then the pictures of `grow_pieces`,
/// `type_glyphs`, `terminal_frames`, `terminal_glyphs`, `terminal_pictures` and `icon_constants`, each in the order of
/// its table.
pub const patterns = named_patterns.values ++ lettered(GrowPiece, &grow_pieces) ++ lettered(TypeGlyph, &type_glyphs) ++ lettered(TerminalFrame, &terminal_frames) ++ lettered(TerminalGlyph, &terminal_glyphs) ++ lettered(TerminalPicture, &terminal_pictures) ++ lettered(IconConstant, &icon_constants);

/// DRAFT: The pictures of the rows of `rows` that hold one, as patterns.
fn lettered(T: type, comptime rows: []const T) [pictured(T, rows)]Pattern {
    var out: [pictured(T, rows)]Pattern = undefined;
    var n: usize = 0;
    for (rows) |r| {
        if (r.letters.len == 0) continue;
        out[n] = .{ .width = if (@hasField(T, "width")) r.width else T.width, .letters = r.letters };
        n += 1;
    }
    return out;
}

fn pictured(T: type, comptime rows: []const T) usize {
    var n: usize = 0;
    for (rows) |r| n += @intFromBool(r.letters.len != 0);
    return n;
}

/// DRAFT: The place in `patterns` of the picture of row `k` of `rows`, one of the tables whose pictures it holds.
pub fn patternOf(T: type, k: usize) u16 {
    const tables = .{ .{ GrowPiece, &grow_pieces }, .{ TypeGlyph, &type_glyphs }, .{ TerminalFrame, &terminal_frames }, .{ TerminalGlyph, &terminal_glyphs }, .{ TerminalPicture, &terminal_pictures }, .{ IconConstant, &icon_constants } };
    var base: usize = named_patterns.values.len;
    inline for (tables) |t| {
        if (t[0] == T) {
            var n = base;
            for (t[1][0..k]) |r| n += @intFromBool(r.letters.len != 0);
            return @intCast(n);
        }
        base += pictured(t[0], t[1]);
    }
    unreachable;
}

/// DRAFT: The place in `patterns` of the pattern of `role`.
pub fn pattern(role: Pattern.Role) u16 {
    return @backingInt(role);
}

const named_patterns = std.EnumArray(Pattern.Role, Pattern).init(.{
    .tunnel_condition = .{ .width = 3, .letters = " g " ++
        "g g" ++
        "  g" ++
        " g " ++
        "   " ++
        " g " },
    .io_name = .{ .width = 7, .letters = "ggg    " ++
        " g     " ++
        " g     " ++
        " g    g" ++
        " g   g " ++
        "ggg g  " ++
        "   g   " ++
        "  g gg " ++
        " g g  g" ++
        "g  g  g" ++
        "   g  g" ++
        "   g  g" ++
        "    gg " },
    .backslash = .{ .width = 4, .letters = ".   " ++
        " .  " ++
        "  . " ++
        "   ." },
    .vi_server_refnum = .{ .width = 13, .letters = "    ggg      " ++
        "    g g      " ++
        "    ggg      " ++
        "   g   g     " ++
        "ggg     ggg  " ++
        "g g     g g  " ++
        "ggg     ggg  " ++
        "        g  g " ++
        "      ggg ggg" ++
        "      ggg g g" ++
        "      ggg ggg" },
    .earlier_merge_errors_row = .{ .width = 18, .letters = "                 #" ++
        "                 #" ++
        "## ##     #      #" ++
        " # ##     ##     #" ++
        "## ##  ######    #" ++
        "#  ##     ##     #" ++
        "          #      #" ++
        "#  ##            #" ++
        "                 #" },
    .earlier_merge_errors_middle = .{ .width = 5, .letters = "## ##" ++
        " # ##" ++
        "## ##" ++
        "#  ##" ++
        "     " ++
        "#  ##" },
    .none = .{ .width = 1, .letters = " " },
    .tunnel_brackets = .{ .width = 7, .letters = "       " ++
        " gg gg " ++
        " g   g " ++
        " g   g " ++
        " g   g " ++
        " gg gg " ++
        "       " },
    .tunnel_bars = .{ .width = 7, .letters = "       " ++
        "#######" ++
        "ggg#ggg" ++
        "ggg#ggg" ++
        "ggg#ggg" ++
        "#######" ++
        "       " },
    .tunnel_default = .{ .width = 7, .letters = "       " ++
        "       " ++
        "  ...  " ++
        "  .g.  " ++
        "  ...  " ++
        "       " ++
        "       " },
    .tunnel_linked_input = .{ .width = 7, .letters = "       " ++
        "#      " ++
        ".#     " ++
        "..#    " ++
        ".#     " ++
        "#      " ++
        "       " },
    .tunnel_linked_output = .{ .width = 7, .letters = "       " ++
        "      #" ++
        "     #." ++
        "    #.." ++
        "     #." ++
        "      #" ++
        "       " },
    .shift_left_arrow = .{ .width = 12, .letters = "            " ++
        "            " ++
        " gggggggggg " ++
        "  gggggggg  " ++
        "   gggggg   " ++
        "    gggg    " ++
        "     gg     " ++
        "            " },
    .shift_right_arrow = .{ .width = 12, .letters = "            " ++
        "     gg     " ++
        "    gggg    " ++
        "   gggggg   " ++
        "  gggggggg  " ++
        " gggggggggg " ++
        "            " ++
        "            " },
    .selector_question = .{ .width = 6, .letters = "      " ++
        "  gg  " ++
        " g  g " ++
        "    g " ++
        "   g  " ++
        "  g   " ++
        "  g   " ++
        "      " ++
        "  g   " ++
        "      " },
    .broken_cross = .{ .width = 10, .letters = "  #    #  " ++
        " #r#  #r# " ++
        "#rrr##rrr#" ++
        " #rr#rrr# " ++
        "  ##rrr#  " ++
        "  #rrr##  " ++
        " #rrr#rr# " ++
        "#rrr##rrr#" ++
        " #r#  #r# " ++
        "  #    #  " },
    .by_name_input = .{ .width = 10, .letters = "      g   " ++
        "      gg  " ++
        "ggggggggg " ++
        "gggggggggg" ++
        "ggggggggg " ++
        "      gg  " ++
        "      g   " },
    .by_name_output = .{ .width = 15, .letters = "           g   " ++
        " ooooo     gg  " ++
        "o oooooggggggg " ++
        "o ooooogggggggg" ++
        "o oooooggggggg " ++
        " ooooo     gg  " ++
        "           g   " },
    .by_name_waveform = .{ .width = 13, .letters = "  g          " ++
        " g g   g     " ++
        "g   g g g   g" ++
        "g   g g g   g" ++
        "     g   g g " ++
        "          g  " },
    .by_name_digital_waveform = .{ .width = 15, .letters = " gggg  gggg  gg" ++
        " g  g  g  g  g " ++
        " g  g  g  g  g " ++
        " g  g  g  g  g " ++
        " g  g  g  g  g " ++
        "gg  gggg  gggg " },
    .by_name_digital_data = .{ .width = 13, .letters = " gg  g  gg  g" ++
        "g  g g g  g g" ++
        "g  g g g  g g" ++
        "g  g g g  g g" ++
        "g  g g g  g g" ++
        " gg  g  gg  g" },
    .film_band = .{ .width = 1, .letters = "#gggggggg#" },
    .film_holes = .{ .width = 12, .letters = "######      " ++
        "#....#      " ++
        "#....#      " ++
        "#....#      " ++
        "#....#      " ++
        "######      " },
    .film_hole_end = .{ .width = 6, .letters = "######" ++
        "#....." ++
        "#....." ++
        "#....." ++
        "#....." ++
        "######" },
    .film_left = .{ .width = 5, .letters = "#gggg" ++
        "g#ggg" ++
        "g#ggg" ++
        "#gggg" },
    .film_right = .{ .width = 5, .letters = "gggg#" ++
        "ggg#g" ++
        "ggg#g" ++
        "gggg#" },
    .strip_reference = .{ .width = 5, .letters = "ggg  " ++
        "g gg " ++
        "g ggg" ++
        "g   g" ++
        "g   g" ++
        "ggggg" },
    .strip_error = .{ .width = 5, .letters = "gg gg" ++
        " g gg" ++
        "gg gg" ++
        "g  gg" ++
        "     " ++
        "g  gg" },
    .strip_library = .{ .width = 12, .letters = "    ggg     " ++
        " gggg g     " ++
        " g  g gggg  " ++
        " g  g g  g  " ++
        " gggg g  g  " ++
        " gggg gggg  " ++
        " g  g gggg  " ++
        " g  g g  g  " ++
        "gg  g g  ggg" ++
        "gg  g g  ggg" ++
        "gggggggggggg" ++
        "gggggggggggg" },
    .strip_property = .{ .width = 11, .letters = "       ggg " ++
        "       ggg " ++
        "gggggggg  g" ++
        "ggggggg    " ++
        "gggggggg  g" ++
        "       ggg " ++
        "       ggg " },
    .strip_method = .{ .width = 12, .letters = "        g   " ++
        "        gg  " ++
        "        gg  " ++
        "g gg gggggg " ++
        "g gg ggggggg" ++
        "g gg gggggg " ++
        "        gg  " ++
        "        gg  " ++
        "        g   " },
    .reference_read = .{ .width = 26, .letters = "   #      k               " ++
        "  # #    # #              " ++
        " ##   ## #                " ++
        "#  ###  #                 " ++
        "#  # #  # #####k####      " ++
        " ##   ##  ## # # # ##     " ++
        "          # # # # ## #    " ++
        "          ## # # # #  #   " ++
        "          # # # # ##   #  " ++
        "          ## # # # #    # " ++
        "          # # # # ########" ++
        "          ## # # # # # # #" ++
        "          # # # # # # # ##" ++
        "          #              #" ++
        "          # # ### ### # ##" ++
        "          # # # # # # #  #" ++
        "          # # # # # # # #k" ++
        "          # # ### ### #  #" ++
        "          #             ##" ++
        "          # ### # ### #  #" ++
        "          # # # # # # # ##" ++
        "          # # # # # # #  #" ++
        "          # ### # ### # ##" ++
        "          #              #" ++
        "          # # # # # # # ##" ++
        "          ################" },
    .reference_write = .{ .width = 26, .letters = "        #                 " ++
        "       # #                " ++
        "      ##  k               " ++
        "     # ###                " ++
        "    #   # k####k####      " ++
        "   #   #  ## # # # ##     " ++
        "  #   #   # # # # ## k    " ++
        "  ## #    ## # # # #  #   " ++
        " # ##     # # # # #k   #  " ++
        "###       ## # # # #    # " ++
        "##        # # k # ########" ++
        "          #k # # # # # # #" ++
        "          # # # # # # # ##" ++
        "          #              #" ++
        "          # # ### ### # ##" ++
        "          # # # # # # #  #" ++
        "          # # # # # # # ##" ++
        "          # # ### ### #  #" ++
        "          #             ##" ++
        "          # ### # ### #  #" ++
        "          # # # # # # # ##" ++
        "          # # # # # # #  #" ++
        "          # ### # ### # ##" ++
        "          #              #" ++
        "          # # # # # # # ##" ++
        "          ################" },
    .strip_event = .{ .width = 5, .letters = "g gg " ++
        " g  g" ++
        "g g g" ++
        "g  g " ++
        " ggg " ++
        "   g " ++
        "  gg " ++
        " gggg" },
    .film_cap = .{ .width = 2, .letters = "##" ++
        ".#" ++
        ".#" ++
        ".#" ++
        ".#" ++
        "##" },
    .for_fold = .{ .width = 9, .letters = "#########" ++
        "#gggggg#g" ++
        "#ggggg#gg" ++
        "#gggg#ggg" ++
        "#ggg#gggg" ++
        "#gg#ggggg" ++
        "#g#gggggg" ++
        "##ggggggg" ++
        "#gggggggg" },
    .while_top_left = .{ .width = 6, .letters = "     g" ++
        "  gggg" ++
        " ggggg" ++
        " ggggg" ++
        " ggggg" ++
        "gggggg" },
    .while_top_left_edge = .{ .width = 6, .letters = "    gg" ++
        "   ggg" ++
        " ggggg" ++
        " ggggg" ++
        " ggggg" ++
        "gggggg" },
    .while_top_right = .{ .width = 6, .letters = "gg    " ++
        "ggg   " ++
        "ggggg " ++
        "ggggg " ++
        "ggggg " ++
        "gggggg" },
    .while_bottom_left = .{ .width = 6, .letters = "gggggg" ++
        "gggggg" ++
        " ggggg" ++
        "  gggg" ++
        "  gggg" ++
        "     g" },
    .while_arrow = .{ .width = 9, .letters = "         " ++
        "         " ++
        "ggggggggg" ++
        " gggggggg" ++
        "  ggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggg   g" },
    .short_while_arrow = .{ .width = 9, .letters = "   gggggg" ++
        "         " ++
        "         " ++
        " gggggggg" ++
        "  ggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggggggg" ++
        "ggggg   g" },
    .hatch = .{ .width = 4, .unstored_phase = true, .letters = ".g.g" ++
        "g.g." ++
        "gg.." ++
        "..gg" },
    .error_hatch = .{ .width = 4, .slant = true, .unstored_phase = true, .letters = "  g " },
    .wire_stripe = .{ .width = 4, .slant = true, .unstored_phase = true, .letters = "g  g" },
    .wire_checker = .{ .width = 2, .slant = true, .unstored_phase = true, .letters = "g " },
    .wire_sparse = .{ .width = 4, .slant = true, .unstored_phase = true, .letters = "  g " },
    .wire_zigzag = .{ .width = 4, .unstored_phase = true, .letters = "gg g" ++
        " ggg" },
    .wire_dashed = .{ .width = 8, .slant = true, .letters = "gggg    " },
    .wire_weave = .{ .width = 8, .letters = "ggg g gg" ++
        "  g   g " ++
        "g ggggg " },
    .case_insensitive = .{ .width = 21, .letters = "....................." ++
        "..gggg..............." ++
        ".gg..gg.............." ++
        ".gg..gg.......ggg...." ++
        ".gggggg.gggg....gg..." ++
        ".gg..gg.......gggg..." ++
        ".gg..gg.gggg.gg.gg..." ++
        ".gg..gg.......ggggg.." ++
        "....................." },
    .selector_left = .{ .width = 6, .letters = "     #" ++
        "   ###" ++
        " #####" ++
        "######" ++
        " #####" ++
        "   ###" ++
        "     #" },
    .selector_down = .{ .width = 7, .letters = "#######" ++
        " ##### " ++
        "  ###  " ++
        "   #   " },
    .selector_right = .{ .width = 6, .letters = "#     " ++
        "###   " ++
        "##### " ++
        "######" ++
        "##### " ++
        "###   " ++
        "#     " },
    .event_stripes = .{ .width = 18, .slant = true, .letters = "      gggggggg    " },
    .index_up = .{ .width = 5, .letters = "  g  " ++
        " ggg " ++
        " ggg " ++
        "ggggg" },
    .index_down = .{ .width = 5, .letters = "ggggg" ++
        " ggg " ++
        " ggg " ++
        "  g  " },
    .cluster = .{ .width = 13, .letters = "ggggg ggg ggg" ++
        "g   g g g    " ++
        "ggggg g g ggg" ++
        "      g g g g" ++
        " ggg  ggg ggg" },
    .arrow = .{ .width = 3, .letters = "g  " ++
        "gg " ++
        "gg " ++
        "ggg" ++
        "gg " ++
        "gg " ++
        "g  " },
    .pointed_arrow = .{ .width = 3, .letters = "g  " ++
        "gg " ++
        "ggg" ++
        "ggg" ++
        "gg " ++
        "g  " },
    .pointed_invoke_arrow = .{ .width = 2, .letters = "g " ++
        "gg" ++
        "gg" ++
        "g " },
    .invoke_arrow = .{ .width = 2, .letters = "g " ++
        "g " ++
        "gg" ++
        "g " ++
        "g " },
    .expanded_arrow = .{ .width = 3, .letters = "g  " ++
        "gg " ++
        "ggg" ++
        "gg " ++
        "g  " },
    .variable_arrow = .{ .width = 4, .letters = "g   " ++
        "gg  " ++
        "ggg " ++
        "gggg" ++
        "ggg " ++
        "gg  " ++
        "g   " },
    .shared_variable_arrow = .{ .width = 5, .letters = "g    " ++
        "gg   " ++
        "ggg  " ++
        "gggg " ++
        "ggggg" ++
        "gggg " ++
        "ggg  " ++
        "gg   " ++
        "g    " },
    .type_definition_corner = .{ .width = 9, .letters = "gggggggg." ++
        "ggggggg. " ++
        "gggggg.  " ++
        "ggggg.   " ++
        "gggg.    " ++
        "ggg.     " ++
        "gg.      " ++
        "g.       " ++
        ".        " },
    .ring_arrows = .{ .width = 9, .letters = "         " ++
        "   g g   " ++
        "  gg gg  " ++
        " ggg ggg " ++
        "  gg gg  " ++
        "   g g   " ++
        "         " },
    .radix_hex = .{ .width = 4, .letters = "g  g" ++
        " gg " ++
        " gg " ++
        "g  g" },
    .radix_decimal = .{ .width = 4, .letters = "   g" ++
        "   g" ++
        " ggg" ++
        "g  g" ++
        "g  g" ++
        " ggg" },
    .radix_binary = .{ .width = 4, .letters = "g   " ++
        "g   " ++
        "ggg " ++
        "g  g" ++
        "g  g" ++
        "ggg " },
    .path = .{ .width = 6, .letters = "gggg  " ++
        "g  g  " ++
        "g  g  " ++
        "gggg  " ++
        "   g  " ++
        "   g  " ++
        "  gggg" ++
        "  g  g" ++
        "  g  g" ++
        "  gggg" },
    .boolean_false = .{ .width = 16, .letters = "gggggggggggggggg" ++
        "gggggggggggggggg" ++
        "gg............gg" ++
        "gg............gg" ++
        "gg....ggggg...gg" ++
        "gg....gg......gg" ++
        "gg....gggg....gg" ++
        "gg....gg......gg" ++
        "gg....gg......gg" ++
        "gg....gg......gg" ++
        "gg............gg" ++
        "gg............gg" ++
        "gggggggggggggggg" ++
        "gggggggggggggggg" },
    .boolean_true = .{ .width = 16, .letters = "gggggggggggggggg" ++
        "gggggggggggggggg" ++
        "gg............gg" ++
        "gg.gggggggggg.gg" ++
        "gg.gg......gg.gg" ++
        "gg.gggg..gggg.gg" ++
        "gg.gggg..gggg.gg" ++
        "gg.gggg..gggg.gg" ++
        "gg.gggg..gggg.gg" ++
        "gg.gggg..gggg.gg" ++
        "gg.gggggggggg.gg" ++
        "gg............gg" ++
        "gggggggggggggggg" ++
        "gggggggggggggggg" },
});

/// DRAFT: A picture of a terminal on the border of a structure that the paint list composes, by the term_bmps the
/// terminal stores and whether its structure `stops` on a conditional terminal: a fill of `fill` over its area inside the ring
/// `inset` pixels wide its letters draw at its edges, then its letters, rows of `width` from its top left, `g` in `color`.
pub const TerminalPicture = struct { term_bmps: i32, stops: bool = false, color: u32, fill: u32, inset: u8, width: u8, letters: []const u8 };

pub const terminal_pictures = [_]TerminalPicture{
    .{ .term_bmps = 1, .color = 0x0000ff, .fill = 0xffffcc, .inset = 2, .width = 16, .letters = "gggggggggggggggg" ++
        "gggggggggggggggg" ++
        "gg            gg" ++
        "gg            gg" ++
        "gg     gg     gg" ++
        "gg            gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg     gg     gg" ++
        "gg            gg" ++
        "gggggggggggggggg" ++
        "gggggggggggggggg" },
    .{ .term_bmps = 2, .color = 0x0000ff, .fill = 0xffffcc, .inset = 2, .width = 16, .letters = "gggggggggggggggg" ++
        "gggggggggggggggg" ++
        "gg            gg" ++
        "gg  g     g   gg" ++
        "gg  gg    g   gg" ++
        "gg  ggg   g   gg" ++
        "gg  gggg  g   gg" ++
        "gg  g ggg g   gg" ++
        "gg  g  gggg   gg" ++
        "gg  g   ggg   gg" ++
        "gg  g    gg   gg" ++
        "gg  g     g   gg" ++
        "gg            gg" ++
        "gg            gg" ++
        "gggggggggggggggg" ++
        "gggggggggggggggg" },
    .{ .term_bmps = 2, .stops = true, .color = 0x0000ff, .fill = 0xffffcc, .inset = 2, .width = 16, .letters = "gggggggggggggggg" ++
        "gggggggggggggggg" ++
        "gg            gg" ++
        "gg gg   g     gg" ++
        "gg gg   g     gg" ++
        "gg g g  g     gg" ++
        "gg g g  g     gg" ++
        "gg g  g g#### gg" ++
        "gg g  g g    #gg" ++
        "gg g   gg rr  gg" ++
        "gg     # rrrr gg" ++
        "gg     # rrrr gg" ++
        "gg     #  rr  gg" ++
        "gg      #    #gg" ++
        "gggggggggggggggg" ++
        "gggggggggggggggg" },
    .{ .term_bmps = 192, .color = 0x007f00, .fill = 0xffffcc, .inset = 1, .width = 16, .letters = "gggggggggggggggg" ++
        "g              g" ++
        "g    ######    g" ++
        "g   #      #   g" ++
        "g  #  rrrr  #  g" ++
        "g #  rrrrrr  # g" ++
        "g # rrrrrrrr # g" ++
        "g # rrrrrrrr # g" ++
        "g # rrrrrrrr # g" ++
        "g # rrrrrrrr # g" ++
        "g #  rrrrrr  # g" ++
        "g  #  rrrr  #  g" ++
        "g   #      #   g" ++
        "g    ######    g" ++
        "g              g" ++
        "gggggggggggggggg" },
    .{ .term_bmps = 0, .color = 0x007f00, .fill = 0xffffcc, .inset = 1, .width = 16, .letters = "gggggggggggggggg" ++
        "g              g" ++
        "g              g" ++
        "g     ggg      g" ++
        "g    g   g     g" ++
        "g   g          g" ++
        "g  g       g   g" ++
        "g  g      ggg  g" ++
        "g  g     ggggg g" ++
        "g  g       g   g" ++
        "g   g     g    g" ++
        "g    g   g     g" ++
        "g     ggg      g" ++
        "g              g" ++
        "g              g" ++
        "gggggggggggggggg" },
    .{ .term_bmps = 214, .color = 0x007f7f, .fill = 0xffffcc, .inset = 1, .width = 14, .letters = "gggggggggggggg" ++
        "g            g" ++
        "g g gg       g" ++
        "g  g  g      g" ++
        "g g g g   g  g" ++
        "g g  g  gggg g" ++
        "g  ggg    g  g" ++
        "g    g       g" ++
        "g   gg       g" ++
        "g  gggg      g" ++
        "g            g" ++
        "gggggggggggggg" },
    .{ .term_bmps = 215, .color = 0x0000ff, .fill = 0xffffcc, .inset = 2, .width = 14, .letters = "gggggggggggggg" ++
        "gggggggggggggg" ++
        "gg          gg" ++
        "gg gggggggg gg" ++
        "gg  g    g  gg" ++
        "gg  g    g  gg" ++
        "gg   gggg   gg" ++
        "gg    gg    gg" ++
        "gg   g  g   gg" ++
        "gg  g    g  gg" ++
        "gg  gggggg  gg" ++
        "gg gggggggg gg" ++
        "gg          gg" ++
        "gggggggggggggg" ++
        "gggggggggggggg" },
};

/// DRAFT: The pages LabVIEW draws behind the front page of a For Loop, from the last, each moved this many pixels
/// right and down from it; the last reaches the right and bottom of the loop's area.
pub const for_pages = [_]i16{ 4, 2 };

/// DRAFT: The width in pixels of the band of the border of a structure of `class`: inside the edge line of a case
/// structure and of an event structure, and at the edge of a disable structure.
pub const StructureBand = struct { class: Object.Class, width: u8 };

pub const structure_bands = [_]StructureBand{
    .{ .class = .case_structure, .width = 5 },
    .{ .class = .event_structure, .width = 7 },
    .{ .class = .disable_structure, .width = 3 },
};

/// DRAFT: The width of the band of the border of a structure of `class`, which `structure_bands` lists.
pub fn structureBand(comptime class: Object.Class) u8 {
    for (structure_bands) |b| {
        if (b.class == class) return b.width;
    }
    unreachable;
}

/// DRAFT: The parts of the strip of a selector label, in pixels: each pager and the down arrow right of the text,
/// each counting one line at an edge.
pub const SelectorStrip = struct { pager: u8, down: u8 };

pub const selector_strip: SelectorStrip = .{ .pager = 8, .down = 10 };

/// DRAFT: Where the parts of the border of a flat or stacked sequence lie, in pixels: the holes of a band from
/// `hole_left` in from its left and `hole_top` below its outer edge, each whole that ends `hole_end` columns or more
/// in from the right, then one cut short where it begins `hole_end` + 2 columns or more in; the caps of the left side
/// as far from the outer edges, `cap_left` in from the left; the sides, their patterns wide, inside a black line; and
/// the separators between the frames of a flat sequence, a black line each side of `separator` columns.
pub const Film = struct { hole_left: u8, hole_top: u8, hole_end: u8, cap_left: u8, separator: u8 };

pub const film: Film = .{ .hole_left = 9, .hole_top = 2, .hole_end = 2, .cap_left = 1, .separator = 5 };

// TODO: holds only the events whose names pictures of snippets show; LabVIEW registers many more.
/// DRAFT: The name a row of a node that registers events shows for the event of `code` it registers.
pub const EventName = struct { code: u32, name: []const u8 };

pub const event_names = [_]EventName{
    .{ .code = 1000, .name = "User Event" },
    .{ .code = 0x0c663c00, .name = "Value Change" },
    .{ .code = 0x0c663c07, .name = "Mouse Enter" },
    .{ .code = 0x0c663c08, .name = "Mouse Leave" },
    .{ .code = 0x0c663c11, .name = "Shortcut Menu Selection (User)" },
};

/// DRAFT: The name `event_names` gives the event of `code`; null where it lists none.
pub fn eventName(code: u32) ?[]const u8 {
    for (event_names) |e| {
        if (e.code == code) return e.name;
    }
    return null;
}

/// DRAFT: Where the pictures of the strip of a node of `class` drawn as rows and linked to no control lie, in pixels:
/// that of its kind, of `role`, `left` and `top` from the node's top left; that of a terminal of its reference, a
/// refnum other than a tag, or of its error cluster `terminal_top` below the top of the terminal and `input_left` in
/// from its left, or for an output `output_left`.
pub const StripKindGlyph = struct { class: Object.Class, role: Pattern.Role, left: u8, top: u8, terminal_top: u8, input_left: u8, output_left: u8 };

pub const strip_kind_glyphs = [_]StripKindGlyph{
    .{ .class = .property_node, .role = .strip_property, .left = 14, .top = 5, .terminal_top = 2, .input_left = 4, .output_left = 5 },
    .{ .class = .invoke_node, .role = .strip_method, .left = 13, .top = 4, .terminal_top = 2, .input_left = 4, .output_left = 5 },
    .{ .class = .call_library, .role = .strip_library, .left = 14, .top = 4, .terminal_top = 2, .input_left = 4, .output_left = 4 },
    .{ .class = .register_for_events, .role = .strip_event, .left = 16, .top = 5, .terminal_top = 2, .input_left = 4, .output_left = 5 },
    .{ .class = .event_refnum_node, .role = .strip_event, .left = 16, .top = 5, .terminal_top = 2, .input_left = 4, .output_left = 5 },
};

test patterns {
    for (patterns) |p| {
        try std.testing.expect(p.width > 0 and p.letters.len % p.width == 0);
        for (p.letters) |c| try std.testing.expect(std.mem.findScalar(u8, " #ko.rgml", c) != null);
    }
    for (terminal_glyphs) |g| try std.testing.expectEqual(TerminalGlyph.width * TerminalGlyph.height, g.letters.len);
    try std.testing.expectEqual(patterns[patternOf(TerminalGlyph, 1)].letters, terminal_glyphs[1].letters);
}

/// DRAFT: A resource tag and what its resources hold, in words a tool can show for a resource it does not decode.
pub const TagName = struct { tag: [4]u8, name: []const u8 };

/// DRAFT: Ascending by tag.
pub const tag_names = [_]TagName{
    .{ .tag = "ADir".*, .name = "LLB directory" },
    // TODO: the count of the links of the block diagram's list, then a word per link, 0 or 1; not decoded.
    .{ .tag = "BDEx".*, .name = "words per link of the block diagram" },
    .{ .tag = "BDHP".*, .name = "block diagram, in a form of LabVIEW 7.0" },
    .{ .tag = "BDHb".*, .name = "block diagram" },
    .{ .tag = "BDHc".*, .name = "block diagram, its uids and rects kept apart" },
    .{ .tag = "BDPW".*, .name = "block diagram password digests" },
    // TODO: two words from LabVIEW 8.0, one, never 0, from 9.0, in every VI and control of 8.0 or later; not decoded.
    .{ .tag = "BDSE".*, .name = "block diagram words" },
    .{ .tag = "BDTS".*, .name = "tags of block diagram objects" },
    // TODO: records after a word that counts them, each two words and a byte, the first word an oid of the block
    // diagram that never falls; not decoded.
    .{ .tag = "BFAL".*, .name = "records that name block diagram objects" },
    .{ .tag = "BKMK".*, .name = "bookmarks" },
    // TODO: a word that counts the words after it, two zero words, then pairs of an oid of the block diagram and a
    // word; held exactly where SUID is; not decoded.
    .{ .tag = "BNID".*, .name = "nodes of the block diagram and numbers" },
    // TODO: sixteen bytes, a digest whose input is not known.
    .{ .tag = "CCSG".*, .name = "compiled code signature" },
    .{ .tag = "CCST".*, .name = "conditional compilation symbols" },
    .{ .tag = "CNST".*, .name = "constant-folded objects" },
    .{ .tag = "CONP".*, .name = "connector pane type" },
    // TODO: a word 1, then two words; not decoded.
    .{ .tag = "COUT".*, .name = "three words" },
    // TODO: names an entry of the top types by its place as a half-word; before LabVIEW 8.6 it holds types of its own,
    // the one it names last; its role is not known.
    .{ .tag = "CPC2".*, .name = "a type beside the connector pane's" },
    // TODO: names an entry of the top types by its place as a half-word, that of CPC2 in all but four documents; its
    // role is not known.
    .{ .tag = "CPD2".*, .name = "a type beside the connector pane's" },
    // TODO: little-endian half-words after a little-endian half-word that counts them, one per parameter of the
    // connector pane; not decoded.
    .{ .tag = "CPMp".*, .name = "a number per connector pane parameter" },
    .{ .tag = "CPSP".*, .name = "polymorphic selector names" },
    // TODO: of a palette, Pascal strings after a word that counts them, file names of VIs among them; in a file of
    // LabVIEW 7.0, of ids other than 0, Pascal strings after a word that counts them, texts of a control such as OFF
    // and ON or the items of a ring, some followed by bytes, whose owners are not decoded.
    .{ .tag = "CPST".*, .name = "polymorphic menu texts, or palette texts" },
    .{ .tag = "CPTM".*, .name = "connector pane type, in a form of LabVIEW 7.0" },
    .{ .tag = "CURS".*, .name = "cursor" },
    .{ .tag = "DFDS".*, .name = "data space values" },
    // TODO: seven words, from LabVIEW 8.0 1 and six zeros, held exactly by a standard or facade VI that holds DFDS; not
    // decoded.
    .{ .tag = "DLDR".*, .name = "seven words" },
    // TODO: one path; not decoded.
    .{ .tag = "DLLP".*, .name = "path of a linked library" },
    .{ .tag = "DSIM".*, .name = "image" },
    .{ .tag = "DSTM".*, .name = "data space type map, in a form of LabVIEW 7.0" },
    .{ .tag = "DTHP".*, .name = "heap types" },
    // TODO: of a palette, one byte, 0 or 2; not decoded.
    .{ .tag = "FLAG".*, .name = "palette flag" },
    // TODO: the count of the links of the front panel's list, then a word per link, 0 or 1; not decoded.
    .{ .tag = "FPEx".*, .name = "words per link of the front panel" },
    .{ .tag = "FPHP".*, .name = "front panel, in a form of LabVIEW 7.0" },
    .{ .tag = "FPHb".*, .name = "front panel" },
    .{ .tag = "FPHc".*, .name = "front panel, its uids and rects kept apart" },
    // TODO: held only by a facade VI: a half-word 0x0800, a zero half-word, then a rect; not decoded.
    .{ .tag = "FPRT".*, .name = "facade rect" },
    // TODO: two words from LabVIEW 8.0, one, never 0, from 9.0, in every VI and control of 8.0 or later; not decoded.
    .{ .tag = "FPSE".*, .name = "front panel words" },
    .{ .tag = "FPTD".*, .name = "front panel datalog type" },
    .{ .tag = "FPTS".*, .name = "tags of front panel objects" },
    .{ .tag = "FTAB".*, .name = "fonts" },
    // TODO: records after a word that counts them, each a byte 1, 2 or 3 and but for 3 a word, those of 2 and 3 nesting
    // as brackets; not decoded.
    .{ .tag = "GCDI".*, .name = "nested records" },
    // TODO: thirteen zero bytes in every file; not decoded.
    .{ .tag = "GCPR".*, .name = "thirteen bytes" },
    // TODO: pairs of words after a word that counts them, the first words rising; not decoded.
    .{ .tag = "GTMI".*, .name = "pairs of words" },
    // TODO: a word 1, then entries of five words after a word that counts them; held exactly where HBUF is; not
    // decoded.
    .{ .tag = "HBIN".*, .name = "entries beside HBUF" },
    // TODO: texts to the end of the body, each after a word that counts its bytes; not decoded.
    .{ .tag = "HBUF".*, .name = "texts" },
    .{ .tag = "HIST".*, .name = "history" },
    .{ .tag = "HLPP".*, .name = "help path" },
    // TODO: of a palette, of its negative id and its name, a counted text, the palette's topic in its help file;
    // nothing else of a palette is decoded.
    .{ .tag = "HLPT".*, .name = "help tag" },
    // TODO: the little-endian word 1 in every file; not decoded.
    .{ .tag = "HLPU".*, .name = "a help word" },
    .{ .tag = "HLPW".*, .name = "help URL" },
    // TODO: the little-endian word 1 in every file; not decoded.
    .{ .tag = "HLPX".*, .name = "a help word" },
    .{ .tag = "ICN#".*, .name = "icon list" },
    .{ .tag = "ICON".*, .name = "icon, 1 bit per pixel" },
    // TODO: words that strictly rise, each less than the length of the compiled code; not decoded.
    .{ .tag = "IPSR".*, .name = "rising words" },
    .{ .tag = "LIBN".*, .name = "owning libraries" },
    .{ .tag = "LIbd".*, .name = "block diagram links" },
    .{ .tag = "LIds".*, .name = "data space links" },
    .{ .tag = "LIfp".*, .name = "front panel links" },
    .{ .tag = "LIvi".*, .name = "VI links" },
    .{ .tag = "LPIN".*, .name = "loop-invariant objects" },
    // TODO: of a palette, paths after a word that counts them; not decoded.
    .{ .tag = "LPTH".*, .name = "palette paths" },
    .{ .tag = "LST#".*, .name = "of a menu" }, // TODO: what it holds is not known
    .{ .tag = "LVSR".*, .name = "VI settings" },
    .{ .tag = "MNGI".*, .name = "picture" },
    .{ .tag = "MUID".*, .name = "largest object id" },
    // TODO: a word that counts the words after it, a zero word, then oids of objects of the block diagram; not decoded.
    .{ .tag = "NUID".*, .name = "objects of the block diagram" },
    // TODO: sixteen bytes, a digest whose input is not known.
    .{ .tag = "OBSG".*, .name = "object signature" },
    // TODO: of a palette of an LLB, of id -1 - k for the palette of id k: the little-endian word 0; not decoded.
    .{ .tag = "PALM".*, .name = "palette word" },
    // TODO: of a palette, one path; not decoded.
    .{ .tag = "PATH".*, .name = "palette path" },
    // TODO: six half-words; not decoded.
    .{ .tag = "PICC".*, .name = "six half-words" },
    .{ .tag = "PICT".*, .name = "QuickDraw picture" },
    .{ .tag = "PLM2".*, .name = "of a palette" }, // TODO: what it holds is not known
    .{ .tag = "PRT ".*, .name = "page setup" },
    .{ .tag = "RTMP".*, .name = "run-time menu path" },
    // TODO: sixteen bytes, a digest whose input is not known.
    .{ .tag = "RTSG".*, .name = "run-time signature" },
    // TODO: a byte 1, then nineteen bytes; not decoded.
    .{ .tag = "SCSR".*, .name = "source signature" },
    // TODO: one Pascal string filling it, else a flattened variant; in an LLB the texts "libraryn VIs" and "libraryn
    // Ctrls" of ids 1 and 2; not decoded.
    .{ .tag = "STR ".*, .name = "string or variant" },
    // TODO: Pascal strings after a half-word that counts them: of a member of an LLB its name alone; of a palette, none
    // in most; not decoded.
    .{ .tag = "STR#".*, .name = "string list" },
    // TODO: in a file of LabVIEW 7.0, of ids other than 0, a text after a word that counts its bytes, a format such as
    // %.0f, whose owner is not decoded.
    .{ .tag = "STRG".*, .name = "description" },
    // TODO: a word that counts the words after it, two zero words, then pairs of an oid of the block diagram and a
    // word; held exactly where BNID is; not decoded.
    .{ .tag = "SUID".*, .name = "terminal holders of the block diagram and numbers" },
    .{ .tag = "TITL".*, .name = "window title" },
    .{ .tag = "TM80".*, .name = "data space type map" },
    .{ .tag = "TRec".*, .name = "text record" },
    .{ .tag = "UCRF".*, .name = "LLB member" },
    .{ .tag = "VCTP".*, .name = "types" },
    .{ .tag = "VICD".*, .name = "compiled code" },
    // TODO: the half-words 0xffff and 0, then pairs of half-words after a half-word that counts them, exactly one half
    // of each 0xffff; not decoded.
    .{ .tag = "VIMS".*, .name = "pairs of half-words" },
    .{ .tag = "VINS".*, .name = "instance VIs" },
    .{ .tag = "VITS".*, .name = "VI tags" },
    // TODO: a word, 0 or 1; not decoded.
    .{ .tag = "VPDP".*, .name = "a word" },
    .{ .tag = "WEMF".*, .name = "Windows enhanced metafile" },
    .{ .tag = "icl4".*, .name = "icon, 4 bits per pixel" },
    .{ .tag = "icl8".*, .name = "icon, 8 bits per pixel" },
    .{ .tag = "ics#".*, .name = "small icon list" },
    .{ .tag = "ics4".*, .name = "small icon, 4 bits per pixel" },
    .{ .tag = "ics8".*, .name = "small icon, 8 bits per pixel" },
    .{ .tag = "vers".*, .name = "version" },
};

/// DRAFT: The type code of what an output terminal of a built-in function carries where the terminal names no type.
pub const Produced = struct { id: u32, code: TypeCode };

pub const produced = [_]Produced{
    .{ .id = 1608, .code = .u8 }, // TODO: whether String To Byte Array's output is of this code or an array of it is not established
};

/// DRAFT: The color, 0xRRGGBB, that LabVIEW draws for the system color of `index`.
pub const SystemColor = struct { index: u8, color: u32 };

// TODO: the indexes 6, 8, 9, 10, 11, 17, 18, 21, 22, 60 and 61 are stored, on front panels and a few block
// diagram objects, but the color they stand for is not established.
/// DRAFT: The system colors whose color the pictures of snippets show: 12 the black of text and of the border of
/// a label, and 55 the white with which a wire's label covers the wire.
pub const system_colors = [_]SystemColor{
    .{ .index = 12, .color = 0x000000 },
    .{ .index = 55, .color = 0xffffff },
};

/// DRAFT: The color `system_colors` gives for `index`; null where it is not established.
pub fn systemColor(index: u8) ?u32 {
    for (system_colors) |s| {
        if (s.index == index) return s.color;
    }
    return null;
}

/// DRAFT: The kinds of value by which LabVIEW colors a wire: the family of the type it carries, of an array that of
/// its element, with a cluster told apart as the error cluster, as one of numbers alone, or as another, a refnum of
/// the kinds that name a VISA resource, an IVI session or a tag told apart as a tag, and a measure by its flavor: a
/// waveform of 64-bit floats, a time stamp, digital data or a digital waveform, or dynamic data.
pub const Ink = enum(u8) { none, float, integer, boolean, string, path, refnum, tag, error_cluster, numeric_cluster, cluster, variant, fixed_point, picture, waveform, time_stamp, digital, dynamic_data };

pub const TypeColor = struct {
    ink: Ink,
    wire: u32,
    terminal: u32,
    constant: u32,

    /// DRAFT: What LabVIEW draws in a color of a kind of value: a wire; the border of a terminal, the picture of its
    /// type and the shell of an array constant; or another constant.
    pub const Use = enum(u8) { wire, terminal, constant };
};

/// DRAFT: The colors, 0xRRGGBB, in which LabVIEW draws a wire, a terminal and a constant of each kind of value.
pub const type_colors = [_]TypeColor{
    .{ .ink = .float, .wire = 0xff7f00, .terminal = 0xff7f00, .constant = 0xff7f00 },
    .{ .ink = .integer, .wire = 0x0000ff, .terminal = 0x0000ff, .constant = 0x0000ff },
    .{ .ink = .boolean, .wire = 0x007f00, .terminal = 0x007f00, .constant = 0x007f00 },
    .{ .ink = .string, .wire = 0xff00ff, .terminal = 0xff00ff, .constant = 0xff00ff },
    .{ .ink = .path, .wire = 0x007f7f, .terminal = 0x007f7f, .constant = 0x007f7f },
    .{ .ink = .refnum, .wire = 0x007f7f, .terminal = 0x007f7f, .constant = 0x007f7f },
    .{ .ink = .error_cluster, .wire = 0x7f7f00, .terminal = 0x7f7f00, .constant = 0x7f7f00 },
    .{ .ink = .numeric_cluster, .wire = 0x993300, .terminal = 0x993300, .constant = 0x993300 },
    .{ .ink = .cluster, .wire = 0xff00ff, .terminal = 0xff00ff, .constant = 0xff00ff },
    .{ .ink = .variant, .wire = 0x7f007f, .terminal = 0x7f007f, .constant = 0x7f007f },
    .{ .ink = .tag, .wire = 0x7f007f, .terminal = 0x7f007f, .constant = 0x7f007f },
    .{ .ink = .fixed_point, .wire = 0x666699, .terminal = 0x666699, .constant = 0x666699 },
    .{ .ink = .picture, .wire = 0x0000ff, .terminal = 0x0000ff, .constant = 0x0000ff },
    // TODO: few pictures draw a waveform constant; its constant color is not proven.
    .{ .ink = .waveform, .wire = 0x990000, .terminal = 0x993300, .constant = 0xff00ff },
    .{ .ink = .time_stamp, .wire = 0x990000, .terminal = 0x990000, .constant = 0x893000 },
    // TODO: few pictures draw a terminal or a constant of digital data; those two colors are not proven.
    .{ .ink = .digital, .wire = 0x007f00, .terminal = 0x007f00, .constant = 0xff00ff },
    // TODO: no picture draws a constant of dynamic data; its constant color is not proven.
    .{ .ink = .dynamic_data, .wire = 0x00007f, .terminal = 0x00007f, .constant = 0x00007f },
};

/// DRAFT: How LabVIEW draws a wire, by the kind and the dimensions of the value it carries.
pub const WireLook = enum(u8) {
    /// DRAFT: a line 1 pixel wide, of a number or refnum
    thin,
    /// DRAFT: a line 2 pixels wide, of an array of one dimension of numbers or refnums
    thick,
    /// DRAFT: two lines 1 pixel wide with a gap of 1 between them, of an array of two dimensions of numbers
    double_line,
    /// DRAFT: two lines 1 pixel wide with a gap of 2 between them, of an array of three dimensions of numbers
    double_line_wide,
    /// DRAFT: two lines 1 pixel wide with a gap of 3 between them, of an array of four dimensions of numbers
    double_line_wider,
    /// DRAFT: a line of every other pixel, of a boolean
    dotted,
    /// DRAFT: two dotted lines, of an array of booleans
    dotted_thick,
    /// DRAFT: three rows of every other pixel, of an array of two dimensions of booleans
    dotted_wide,
    /// DRAFT: four rows of every other pixel, of an array of three dimensions of booleans
    dotted_wider,
    /// DRAFT: two rows of three pixels in every four, of a string, a path or a tag
    zigzag,
    /// DRAFT: the zigzag between two lines, of an array of strings or paths
    chain,
    chain_wide,
    /// DRAFT: five rows of the zigzag, of an array of three dimensions of strings or paths
    chain_wider,
    /// DRAFT: two lines with every other pair of pixels between them, of a cluster
    braid,
    braid_wide,
    braid_dense,
    braid_dense_wide,
    braid_dense_wider,
    /// DRAFT: two lines with every fourth pixel between them, of a time stamp
    braid_sparse,
    braid_sparse_wide,
    /// DRAFT: the pattern LabVIEW draws for a map
    weave,
    /// DRAFT: two olive lines with a row striped black and yellow between them, of the error cluster
    error_braid,
    /// DRAFT: the middle row of a braid, of a waveform, inside two lines of the color of its terminals
    waveform,
    waveform_wide,
    /// DRAFT: three rows of the middle of a braid inside the two lines, of an array of two dimensions of waveforms
    waveform_wider,
    /// DRAFT: dashes of black, of a broken wire
    dashed,
    // TODO: no picture paired with the file of its class has confirmed the rule for pens a class stores.
    /// DRAFT: the pens of a LabVIEW class, of a refnum of the class or an array of them: the edge pen fills every
    /// row of its band, as many as the depth it was last drawn at, and the core pen every row but the first and the
    /// last. A pixel at heap point x, y draws its pen's foreground where the pattern's bit is set and its background
    /// where it is clear: bit (x + p) mod 8 of row (y + q) mod 8 on a horizontal run, bit (y + q) mod 8 of row
    /// (x + p) mod 8 on a vertical one, with one phase p, q for the picture.
    pens,
};

/// DRAFT: The rows across its route that a wire of `look` draws in, `top` to `bottom`, counting toward the bottom
/// of a horizontal run and the right of a vertical one, its route at 0; the texture they are drawn in, or of an
/// `edged` band its first and last rows solid and the rows between in the gap color and then the `inner` texture;
/// and the rectangles of the dot at each junction, the `ring` inside it drawn in the color of the inner texture, the
/// gap color where an edged band has none, and the `center` drawn in the gap color and then the band's inner texture.
pub const WireBand = struct { look: WireLook, top: i16, bottom: i16, texture: WireFill = .solid, edged: bool = false, inner: WireFill = .none, dot: WireDot = .plus, ring: WireDot = .none, center: WireDot = .none };

/// DRAFT: Which pixels of a run's rows LabVIEW draws in the ink: every one, none, or those of the pattern of
/// `catalog.patterns` for the texture. At heap point x, y with the one phase of the picture, the stripe draws where
/// (x + y) mod 4 is 0 or 3, the checker where x + y is even, the sparse texture where (x + y) mod 4 is 2, the zigzag
/// where (x + 2 (y mod 2)) mod 4 is not 2; the dashes, of no phase, where (x + y) mod 8 is below 4.
pub const WireFill = enum(u8) { none, solid, stripe, checker, sparse, zigzag, dashed, weave };

/// DRAFT: A rectangle around a point where runs of a wire meet, its sides as offsets from the point, inclusive.
pub const Around = struct { left: i8, top: i8, right: i8, bottom: i8 };

/// DRAFT: A shape drawn around a junction of a wire, as the rectangles `rects` gives.
pub const WireDot = enum(u8) {
    none,
    /// DRAFT: five pixels square but its corners
    plus,
    /// DRAFT: of a band of two rows, those rows and a pixel further for each row less wide
    diamond,
    /// DRAFT: seven pixels square but two pixels off each corner
    octagon,
    square_3,
    /// DRAFT: the band of two rows a pixel further on either side, and its columns a row further above and below
    zigzag_center,

    /// DRAFT: The rectangles whose union the shape `d` is.
    pub fn rects(d: WireDot) []const Around {
        return switch (d) {
            .none => &.{},
            .plus => &.{ .{ .left = -1, .top = -2, .right = 1, .bottom = 2 }, .{ .left = -2, .top = -1, .right = 2, .bottom = 1 } },
            .diamond => &.{ .{ .left = -1, .top = -3, .right = 0, .bottom = 2 }, .{ .left = -2, .top = -2, .right = 1, .bottom = 1 }, .{ .left = -3, .top = -1, .right = 2, .bottom = 0 } },
            .octagon => &.{ .{ .left = -1, .top = -3, .right = 1, .bottom = 3 }, .{ .left = -2, .top = -2, .right = 2, .bottom = 2 }, .{ .left = -3, .top = -1, .right = 3, .bottom = 1 } },
            .square_3 => &.{.{ .left = -1, .top = -1, .right = 1, .bottom = 1 }},
            .zigzag_center => &.{ .{ .left = -2, .top = -1, .right = 1, .bottom = 0 }, .{ .left = -1, .top = -2, .right = 0, .bottom = -2 }, .{ .left = -1, .top = 1, .right = 0, .bottom = 1 } },
        };
    }
};

// TODO: no picture has confirmed the color of a wire whose type the table gives no color.
/// DRAFT: The color of a wire broken, whose dashes are black, and of a wire whose type the table gives no color.
pub const WireInk = enum(u32) { broken = 0x000000, untyped = 0x2b2b2b };

/// DRAFT: How much nearer white than its wire LabVIEW draws the pixel where a thin wire turns, in 256ths of each
/// channel's distance from white with the rest truncated, by whether the upright run leaves the turn down or up.
pub const TurnShare = enum(u16) {
    down = 24,
    up = 8,

    /// DRAFT: The color LabVIEW draws the turn of a thin wire of `color`, 0xRRGGBB, in.
    pub fn of(share: TurnShare, color: u32) u32 {
        var out: u32 = 0;
        for ([_]u5{ 16, 8, 0 }) |shift| out |= (0xff - ((0xff - (color >> shift & 0xff)) * (0x100 - @as(u32, @backingInt(share))) >> 8)) << shift;
        return out;
    }
};

/// DRAFT: The colors of the braid of the error cluster inside its edges: its stripes and the gap between them.
pub const ErrorBraid = enum(u32) { ink = 0x000000, gap = 0xffff00 };

// TODO: the dots of dotted_thick, dotted_wide, dotted_wider, chain_wide, chain_wider, the wide braids, weave, the wide waveforms and dashed wires are those drawn
// before the pictures were measured; the pictures of their junctions do not yet agree on one rule.
pub const wire_bands = [_]WireBand{
    .{ .look = .thin, .top = 0, .bottom = 0 },
    .{ .look = .thick, .top = -1, .bottom = 0, .dot = .diamond },
    .{ .look = .double_line, .top = -1, .bottom = 1, .edged = true, .dot = .octagon, .ring = .plus },
    // TODO: no picture shows a junction of the two wider double lines; their dot is the default of the looks whose dot is not seen.
    .{ .look = .double_line_wide, .top = -2, .bottom = 1, .edged = true },
    .{ .look = .double_line_wider, .top = -2, .bottom = 2, .edged = true },
    .{ .look = .dotted, .top = 0, .bottom = 0, .texture = .checker, .center = .square_3 },
    .{ .look = .dotted_thick, .top = -1, .bottom = 0, .texture = .checker, .center = .plus },
    .{ .look = .dotted_wide, .top = -1, .bottom = 1, .texture = .checker },
    .{ .look = .dotted_wider, .top = -2, .bottom = 1, .texture = .checker },
    .{ .look = .zigzag, .top = -1, .bottom = 0, .texture = .zigzag, .dot = .diamond, .center = .zigzag_center },
    .{ .look = .chain, .top = -1, .bottom = 1, .texture = .zigzag, .dot = .octagon, .center = .plus },
    .{ .look = .chain_wide, .top = -2, .bottom = 1, .texture = .zigzag },
    .{ .look = .chain_wider, .top = -2, .bottom = 2, .texture = .zigzag },
    .{ .look = .braid, .top = -1, .bottom = 1, .edged = true, .inner = .stripe, .dot = .octagon, .ring = .plus, .center = .square_3 },
    .{ .look = .braid_wide, .top = -2, .bottom = 1, .edged = true, .inner = .stripe },
    .{ .look = .braid_dense, .top = -1, .bottom = 1, .edged = true, .inner = .checker, .dot = .octagon, .ring = .plus, .center = .square_3 },
    .{ .look = .braid_dense_wide, .top = -2, .bottom = 1, .edged = true, .inner = .checker },
    .{ .look = .braid_dense_wider, .top = -2, .bottom = 2, .edged = true, .inner = .checker },
    .{ .look = .braid_sparse, .top = -1, .bottom = 1, .edged = true, .inner = .sparse, .dot = .octagon, .ring = .plus, .center = .square_3 },
    .{ .look = .braid_sparse_wide, .top = -2, .bottom = 1, .edged = true, .inner = .sparse },
    .{ .look = .weave, .top = -1, .bottom = 1, .texture = .weave },
    .{ .look = .error_braid, .top = -1, .bottom = 1, .edged = true, .inner = .stripe, .dot = .octagon, .ring = .plus, .center = .square_3 },
    .{ .look = .waveform, .top = 0, .bottom = 0, .texture = .stripe, .dot = .octagon, .ring = .plus, .center = .square_3 },
    .{ .look = .waveform_wide, .top = -1, .bottom = 0, .texture = .stripe },
    .{ .look = .waveform_wider, .top = -1, .bottom = 1, .texture = .stripe },
    .{ .look = .dashed, .top = 0, .bottom = 0, .texture = .dashed },
    .{ .look = .pens, .top = -1, .bottom = 1 },
};

// TODO: fitted to the smoothed pictures of attachment arrows; the outline LabVIEW draws is not established.
/// DRAFT: The outline of the arrow from a label to what it is attached to, in quarter pixels: the width of its shaft,
/// which runs from the middle of the pixel it starts at toward the middle of the pixel of its tip and stops `shaft_stop`
/// short of it, and its head, the tip, two barbs `head_length` back from it and `head_half_width` to either side,
/// and between them a notch `head_notch` toward the tip.
pub const AttachmentArrow = struct { shaft_width: i16, shaft_stop: i16, head_length: i16, head_half_width: i16, head_notch: i16 };

pub const attachment_arrow: AttachmentArrow = .{ .shaft_width = 8, .shaft_stop = 44, .head_length = 47, .head_half_width = 16, .head_notch = 12 };

/// DRAFT: The colors of the rows LabVIEW draws a wire of a typed refnum in around the look of the value it refers
/// to: its outer rows, and the rows between them and a look narrower than the rest.
pub const RefnumShell = enum(u32) { line = 0x00a0a0, pad = 0xcccccc };

// TODO: the order of the bits of a row, the first pixel in the highest, rests on no pattern whose rows tell it.
/// DRAFT: A pen LabVIEW draws the wires of a LabVIEW class with: its foreground and its background, 0xRRGGBB,
/// and the eight rows of its pattern, a bit to a pixel.
pub const Pen = struct { foreground: u32, background: u32, pattern: [8]u8 };

/// DRAFT: The pens a LabVIEW class stores for its wires, as `WireLook.pens` draws them.
pub const ClassPens = struct { core: Pen, edge: Pen };

// TODO: the pictures tell the core pen's colors only as the pair they draw, not which is its foreground, and the
// patterns only up to the phase of the picture.
/// DRAFT: The pens of LabVIEW Object, which LabVIEW draws the wires of a class with where the class's file is not
/// at hand.
pub const default_pens: ClassPens = .{
    .core = .{ .foreground = 0x000000, .background = 0xcc0066, .pattern = @splat(0xe0) },
    .edge = .{ .foreground = 0xcc0066, .background = 0xffffff, .pattern = @splat(0xfb) },
};

test wire_bands {
    for (wire_bands, 0..) |b, k| try std.testing.expectEqual(k, @backingInt(b.look));
}

// TODO: which kind of item LabVIEW draws the cyan strip for is not established; it is named by its color.
/// DRAFT: The kinds of item of a property or invoke node by which LabVIEW colors the strip above the node's rows,
/// each in its color 0xRRGGBB: a private property or method draws it tan.
pub const StripKind = enum(u32) { ordinary = 0xffffcc, private = 0xd1bb80, cyan = 0xccffff };

/// DRAFT: An item of a property or invoke node whose strip LabVIEW colors other than an ordinary one: of the class
/// `class` the node names, the property `item` of code `code`, or where `item` is empty the method `method`.
pub const StripItem = struct { class: []const u8, item: []const u8 = "", code: i32 = 0, method: []const u8 = "", kind: StripKind };

// TODO: incomplete; an item not listed is taken as ordinary until a source states its scope. The private scope of
// `PackedLibrary`, `Get Pal Menu Info`, `Populate Provider Tree` and `ResolveSymbolicPaths` is stated by no source,
// only by the tan strip pictures draw for them; the cyan items are those pictures show alone in a node.
/// DRAFT: The items whose strip is other than an ordinary one: the private properties and methods, and the items
/// pictures show in a cyan strip.
pub const strip_items = [_]StripItem{
    .{ .class = "App", .item = "App.VerLVFmt", .code = 0x37, .kind = .private },
    .{ .class = "App", .item = "App.SearchPaths", .code = 0x58, .kind = .private },
    .{ .class = "App", .item = "App.LVTarget", .code = 0x83, .kind = .private },
    .{ .class = "App", .item = "App.VersionYearNumberOnly", .code = 0x109, .kind = .private },
    .{ .class = "VI", .method = "Fake Exec State", .kind = .private },
    .{ .class = "Library", .item = "PackedLibrary", .code = 901069882, .kind = .private },
    .{ .class = "App", .method = "Get Pal Menu Info", .kind = .private },
    .{ .class = "Project", .method = "Populate Provider Tree", .kind = .private },
    .{ .class = "LVTarget", .method = "ResolveSymbolicPaths", .kind = .private },
    .{ .class = "TopLvlDiag", .item = "Color", .code = 104290304, .kind = .cyan },
    .{ .class = "VI", .item = "Diagram", .code = 572, .kind = .cyan },
    .{ .class = "FLoop", .item = "Bounds Rect", .code = 103983114, .kind = .cyan },
    .{ .class = "Ctl", .item = "Locals", .code = 104013834, .kind = .cyan },
    .{ .class = "Lcl", .item = "CtrlName", .code = 104158208, .kind = .cyan },
    .{ .class = "Wire", .item = "Joints[]", .code = 104271877, .kind = .cyan },
};

/// DRAFT: The cream LabVIEW fills the inside of the box of a terminal on a structure's border with where it draws
/// a glyph over it rather than the color of the value.
pub const tunnel_fill = 0xffffcc;

/// DRAFT: The box LabVIEW draws a terminal of one of `classes` on a structure's border in where a shown wire meets
/// it: a border `border` pixels wide, in `node_border` where `node_ink` and else in the color of
/// the value, around its inside.
pub const BorderBox = struct { border: u8, node_ink: bool, classes: []const Object.Class };

/// DRAFT: The boxes of the tunnels of loops, case, sequence, disable and In Place Element structures, of shift registers
/// and of the selector of a case structure.
pub const border_boxes = [_]BorderBox{
    .{ .border = 1, .node_ink = true, .classes = &.{ .loop_tunnel, .case_tunnel, .sequence_tunnel, .sequence_frame_tunnel, .disable_tunnel, .in_place_border_terminal } },
    .{ .border = 2, .node_ink = false, .classes = &.{ .left_shift_register, .right_shift_register } },
    .{ .border = 1, .node_ink = false, .classes = &.{.case_selector_terminal} },
};

/// DRAFT: The row of `border_boxes` for `class`; null where it holds none.
pub fn borderBox(class: Object.Class) ?BorderBox {
    for (border_boxes) |b| {
        if (std.mem.findScalar(Object.Class, b.classes, class) != null) return b;
    }
    return null;
}

/// DRAFT: The dark olive gray LabVIEW draws the border of a property or invoke node or a node that grows in, the
/// pictures of the strip of a property or invoke node, the arrows of its rows and of a panel terminal shown as a box,
/// and the boxes of the tunnels of loops, case, sequence and disable structures.
pub const node_border = 0x4c4c3d;

/// DRAFT: A color, 0xRRGGBB, the paint list paints that pictures also show drawn in each color of `drawn`; a color
/// may have more than one row.
pub const KnownColor = struct { color: u32, drawn: []const u32 };

pub const known_colors = drawn_colors ++ crisp_turns;

/// DRAFT: The turns of thin wires in each wire color, which pictures also show drawn in the color of the wire.
const crisp_turns = turns: {
    const wires = [_]u32{ @backingInt(WireInk.broken), @backingInt(WireInk.untyped) };
    var out: [2 * (type_colors.len + wires.len)]KnownColor = undefined;
    for (type_colors, 0..) |t, k| {
        out[2 * k] = .{ .color = TurnShare.down.of(t.wire), .drawn = &.{t.wire} };
        out[2 * k + 1] = .{ .color = TurnShare.up.of(t.wire), .drawn = &.{t.wire} };
    }
    for (wires, type_colors.len..) |c, k| {
        out[2 * k] = .{ .color = TurnShare.down.of(c), .drawn = &.{c} };
        out[2 * k + 1] = .{ .color = TurnShare.up.of(c), .drawn = &.{c} };
    }
    break :turns out;
};

const drawn_colors = [_]KnownColor{
    .{ .color = node_border, .drawn = &.{ 0x000000, 0x444444 } },
    .{ .color = 0x000000, .drawn = &.{ 0x444444, 0x474747 } },
    .{ .color = 0x993300, .drawn = &.{0x990000} },
    .{ .color = 0x7f007f, .drawn = &.{0x660066} },
    .{ .color = 0xffffcc, .drawn = &.{0xffffd7} },
    .{ .color = 0xffffd7, .drawn = &.{0xffffcc} },
    .{ .color = 0x4c4cff, .drawn = &.{0x3232ff} },
    .{ .color = 0xb2b2ff, .drawn = &.{0xcbcbff} },
    .{ .color = 0xff4cff, .drawn = &.{0xff32ff} },
    .{ .color = 0xffb2ff, .drawn = &.{0xffcbff} },
    .{ .color = 0x4ca54c, .drawn = &.{0x329832} },
    .{ .color = 0xb2d8b2, .drawn = &.{0xcbe5cb} },
    .{ .color = 0x4ca5a5, .drawn = &.{0x329898} },
    .{ .color = 0xb2d8d8, .drawn = &.{0xcbe5e5} },
    .{ .color = 0xa5a54c, .drawn = &.{0x989832} },
    .{ .color = 0xd8d8b2, .drawn = &.{0xe5e5cb} },
    .{ .color = 0xa54ca5, .drawn = &.{0x983298} },
    .{ .color = 0xd8b2d8, .drawn = &.{0xe5cbe5} },
    .{ .color = 0xffa54c, .drawn = &.{0xff9832} },
    .{ .color = 0xffd8b2, .drawn = &.{0xffe5cb} },
    .{ .color = 0xe0c1b2, .drawn = &.{0xe0b2b2} },
    // TODO: these mid and light tones lie a step off the share of the way to white in a channel or two; whether
    // LabVIEW draws them or a capture rounds them is not established.
    .{ .color = 0x4c4cff, .drawn = &.{0x4b4bff} },
    .{ .color = 0xff4cff, .drawn = &.{0xff4bff} },
    .{ .color = 0x4ca54c, .drawn = &.{0x4ba44b} },
    .{ .color = 0xb2d8b2, .drawn = &.{0xb2d9b2} },
    .{ .color = 0x4ca5a5, .drawn = &.{0x4ba4a4} },
    .{ .color = 0xb2d8d8, .drawn = &.{0xb2d9d9} },
    .{ .color = 0xa5a54c, .drawn = &.{0xa4a44b} },
    .{ .color = 0xd8d8b2, .drawn = &.{0xd9d9b2} },
    .{ .color = 0xa54ca5, .drawn = &.{0xa44ba4} },
    .{ .color = 0xd8b2d8, .drawn = &.{0xd9b2d9} },
    .{ .color = 0xffa54c, .drawn = &.{0xffa44b} },
    .{ .color = 0xffd8b2, .drawn = &.{0xffd9b2} },
    .{ .color = 0xb7704c, .drawn = &.{ 0xb76f4c, 0xb7704b, 0xb8704c } },
    .{ .color = 0xe0c1b2, .drawn = &.{0xe0c2b2} },
};

/// DRAFT: Another form pictures show a row of the paint list in, of the row whose `part`, `pattern` or
/// `function_icon`, and `icon` are those given: the row `other` of `patterns` for a pattern, of `pictures` for a
/// function icon, placed `left` and `top` pixels from the top left of the row's rect.
pub const Form = struct { part: Paint.Part, icon: u16, other: u16, left: i16 = 0, top: i16 = 0 };

pub const forms = [_]Form{
    .{ .part = .pattern, .icon = pattern(.arrow), .other = pattern(.pointed_arrow) },
    .{ .part = .pattern, .icon = pattern(.invoke_arrow), .other = pattern(.pointed_invoke_arrow) },
    .{ .part = .pattern, .icon = pattern(.while_arrow), .other = pattern(.short_while_arrow) },
    .{ .part = .pattern, .icon = growPiece(.merge_errors, .row), .other = pattern(.earlier_merge_errors_row), .top = -2 },
    .{ .part = .pattern, .icon = growPiece(.merge_errors, .middle), .other = pattern(.earlier_merge_errors_middle), .left = 7 },
    .{ .part = .pattern, .icon = pattern(.type_definition_corner), .other = pattern(.none) },
    .{ .part = .function_icon, .icon = functionIcon(1535), .other = class_constant_picture + 1 },
    .{ .part = .function_icon, .icon = functionIcon(8070), .other = class_constant_picture + 2 },
};

/// DRAFT: The pictures of the other forms of function icons `forms` gives, in its order.
const earlier_icons = [_]Bytes{ .of(@embedFile("icons/1535_earlier.png")), .of(@embedFile("icons/8070_earlier.png")) };

/// DRAFT: The place in `patterns` of the first piece of `grow_pieces` of `class` drawn `at`.
fn growPiece(class: Object.Class, at: GrowPiece.At) u16 {
    for (grow_pieces, 0..) |x, k| {
        if (x.class == class and x.at == at) return patternOf(GrowPiece, k);
    }
    unreachable;
}

/// DRAFT: The row of `function_icons` of `function` that holds no bit of its obj_flags.
fn functionIcon(function: u32) u16 {
    for (function_icons, 0..) |x, k| {
        if (x.function == function and x.obj_flags_mask == 0) return k;
    }
    unreachable;
}

/// DRAFT: The nodes drawn with an `icon_fills` fill whose border LabVIEW draws in `node_border` rather than black,
/// beside those that grow.
pub const node_border_classes = [_]Object.Class{ .decimate_array, .decompose_array_node, .decompose_cluster_node, .index_bundle_cluster_array, .matlab_node, .node0042, .python_node, .unbundle };

/// DRAFT: The color, 0xRRGGBB, in which LabVIEW fills the icon of a node of each class behind its picture.
pub const IconFill = struct { color: u32, classes: []const Object.Class };

/// DRAFT: White for global and shared variables and a few nodes, pale yellow for the built-in functions of arrays,
/// strings and clusters and for VI Server References.
pub const icon_fills = [_]IconFill{
    .{ .color = 0xffffff, .classes = &.{ .variable, .shared_variable, .call_by_reference, .decompose_cluster_node, .expression_node, .convert_unit } },
    .{ .color = 0xffffcc, .classes = &.{ .vi_server_reference, .array_subset, .build_array, .bundle, .concatenate_strings, .decimate_array, .decompose_array_node, .decompose_data_val_ref_node, .delete_from_array, .feedback_initializer, .feedback_node, .format_into_string, .index_array, .index_bundle_cluster_array, .initialize_array, .insert_into_array, .merge_errors, .node0042, .open_variable_connection, .python_node, .replace_array_subset, .reshape_array, .scan_from_string, .unbundle, .write_variable, .matlab_node, .compound_arithmetic } },
};

/// DRAFT: The color `icon_fills` gives for `class`; null where it gives none.
pub fn iconFill(class: Object.Class) ?u32 {
    for (icon_fills) |f| {
        for (f.classes) |c| {
            if (c == class) return f.color;
        }
    }
    return null;
}

/// DRAFT: The frame LabVIEW draws a panel terminal in, by whether its control is an indicator, by its `look` and, of a
/// box, by the dimensions of its array, 0 for a scalar: rows of `width` letters from its top left, `g` in the color
/// of its type. A box takes the glyph `terminal_glyphs` gives for its type or that of its elements, an icon the
/// picture `control_icons` gives for its control and the one `type_glyphs` gives, the glyph `glyph_left` and
/// `glyph_top` pixels in from its top left; a box its arrow `arrow_left` and `arrow_top` pixels in.
pub const TerminalFrame = struct {
    indicator: bool,
    look: Look,
    dims: u8,
    glyph_left: u8,
    glyph_top: u8,
    arrow_left: u8 = 0,
    arrow_top: u8 = 0,
    width: u8,
    letters: []const u8,

    /// DRAFT: How a panel terminal is shown: as a box, or as the icon of its control.
    pub const Look = enum(u8) { box, icon };
};

pub const terminal_frames = [_]TerminalFrame{
    .{ .indicator = false, .look = .box, .dims = 0, .glyph_left = 8, .glyph_top = 4, .arrow_left = 27, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gg....................llllllllmm" ++
        "gg.gggggggggggggggggggmmmmmmmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.g..................llllllmlmm" ++
        "gg.gggggggggggggggggggmmmmmmmlmm" ++
        "gg....................llllllllmm" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = true, .look = .box, .dims = 0, .glyph_left = 8, .glyph_top = 4, .arrow_left = 4, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "g..............................g" ++
        "mlllllllll.....................g" ++
        "mllmmmmmmmggggggggggggggggggg..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmllllll..................g..g" ++
        "mllmmmmmmmggggggggggggggggggg..g" ++
        "mlllllllll.....................g" ++
        "g..............................g" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = false, .look = .box, .dims = 1, .glyph_left = 8, .glyph_top = 4, .arrow_left = 27, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gg....................llllllllmm" ++
        "gg...ggg..............llmmmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...g................llllmlllmm" ++
        "gg...ggg..............llmmmlllmm" ++
        "gg....................llllllllmm" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = true, .look = .box, .dims = 1, .glyph_left = 8, .glyph_top = 4, .arrow_left = 4, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "g..............................g" ++
        "mlllllllll.....................g" ++
        "mllllmmmll..............ggg....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmllll................g....g" ++
        "mllllmmmll..............ggg....g" ++
        "mlllllllll.....................g" ++
        "g..............................g" ++
        "gggggggggggggggggggggggggggggggg" },
    // TODO: the letters M and L are those of an array of one dimension; no picture judged proves them.
    .{ .indicator = false, .look = .box, .dims = 2, .glyph_left = 8, .glyph_top = 4, .arrow_left = 27, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gg....................llllllllmm" ++
        "gg...ggg..............llmmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...gg...............lllmmlllmm" ++
        "gg...ggg..............llmmmlllmm" ++
        "gg....................llllllllmm" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = true, .look = .box, .dims = 2, .glyph_left = 8, .glyph_top = 4, .arrow_left = 4, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "g..............................g" ++
        "mlllllllll.....................g" ++
        "mllllmmmll..............ggg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmlll...............gg....g" ++
        "mllllmmmll..............ggg....g" ++
        "mlllllllll.....................g" ++
        "g..............................g" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = false, .look = .box, .dims = 3, .glyph_left = 8, .glyph_top = 4, .arrow_left = 27, .arrow_top = 5, .width = 32, .letters = "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gg....................llllllllmm" ++
        "gg..gggg..............llmmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..ggg...............lllmmmllmm" ++
        "gg..gggg..............llmmmmllmm" ++
        "gg....................llllllllmm" ++
        "gggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggg" },
    .{ .indicator = false, .look = .icon, .dims = 0, .glyph_left = 12, .glyph_top = 30, .width = 38, .letters = "gggggggggggggggggggggggggggggggggggggg" ++
        "gggggggggggggggggggggggggggggggggggggg" ++
        "gg..................................gg" ++
        "gg.gggggggggggggggggggggggggggggggg.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              #.gg" ++
        "gg.g                              .#gg" ++
        "gg.g                              ..#g" ++
        "gg.g                              .#gg" ++
        "gg.g                              #.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g                              g.gg" ++
        "gg.g       gggggggggggggggg       g.gg" ++
        "gg.g       g..............g       g.gg" ++
        "gg.g       g..............g       g.gg" ++
        "gg.g       g..............g       g.gg" ++
        "gg.g       g..............g       g.gg" ++
        "gg.ggggggggg..............ggggggggg.gg" ++
        "gg..................................gg" ++
        "gggggggggggg..............gggggggggggg" ++
        "gggggggggggggggggggggggggggggggggggggg" },
    .{ .indicator = true, .look = .icon, .dims = 0, .glyph_left = 12, .glyph_top = 30, .width = 38, .letters = "gggggggggggggggggggggggggggggggggggggg" ++
        "g....................................g" ++
        "g....................................g" ++
        "g..gggggggggggggggggggggggggggggggg..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g.#g                              g..g" ++
        "g.##                              g..g" ++
        "g.#.#                             g..g" ++
        "g.#..#                            g..g" ++
        "g.#...#                           g..g" ++
        "g.#..#                            g..g" ++
        "g.#.#                             g..g" ++
        "g.##                              g..g" ++
        "g.#g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g                              g..g" ++
        "g..g       gggggggggggggggg       g..g" ++
        "g..g       g..............g       g..g" ++
        "g..g       g..............g       g..g" ++
        "g..g       g..............g       g..g" ++
        "g..g       g..............g       g..g" ++
        "g..ggggggggg..............ggggggggg..g" ++
        "g....................................g" ++
        "g....................................g" ++
        "gggggggggggggggggggggggggggggggggggggg" },
};

/// DRAFT: The frame `terminal_frames` gives for `look`, `dims` and `indicator`; null where it gives none.
pub fn terminalFrame(look: TerminalFrame.Look, dims: usize, indicator: bool) ?u16 {
    for (terminal_frames, 0..) |f, k| {
        if (f.look == look and f.dims == dims and f.indicator == indicator) return @intCast(k);
    }
    return null;
}

/// DRAFT: The bold glyph LabVIEW draws in the box of a panel terminal for a value of type code `code`, over its frame
/// where the frame's row places its glyph: `height` rows of `width` letters, a
/// `g` turning a pixel of the frame that is `.` to the color of the terminal and one that is `l` to `m`.
pub const TerminalGlyph = struct {
    code: TypeCode,
    /// DRAFT: the kind of value the type draws as that the glyph is of; any where none
    ink: Ink = .none,
    letters: []const u8,

    pub const width = 16;
    pub const height = 7;
};

const enum_terminal_glyph = "                " ++
    "      g   g     " ++
    "     gg   gg    " ++
    "    ggg   ggg   " ++
    "    ggg   ggg   " ++
    "     gg   gg    " ++
    "      g   g     ";

pub const terminal_glyphs = [_]TerminalGlyph{
    .{ .code = .cluster, .ink = .numeric_cluster, .letters = "                " ++
        "                " ++
        "  ggggg ggg ggg " ++
        "  g   g g g     " ++
        "  ggggg g g ggg " ++
        "        g g g g " ++
        "   ggg  ggg ggg " },
    .{ .code = .measure_data, .ink = .waveform, .letters = "                " ++
        "    g           " ++
        "   g g   g      " ++
        "  g   g g g   g " ++
        "  g   g g g   g " ++
        "       g   g g  " ++
        "            g   " },
    .{ .code = .measure_data, .ink = .time_stamp, .letters = "                " ++
        "    ggggggg     " ++
        "     g   g      " ++
        "      g g       " ++
        "      ggg       " ++
        "     ggggg      " ++
        "    ggggggg     " },
    .{ .code = .measure_data, .ink = .digital, .letters = "                " ++
        "  gggg  gggg  gg" ++
        "  g  g  g  g  g " ++
        "  g  g  g  g  g " ++
        "  g  g  g  g  g " ++
        "  g  g  g  g  g " ++
        " gg  gggg  gggg " },
    .{ .code = .measure_data, .ink = .dynamic_data, .letters = "                " ++
        "   g     gggggg " ++
        "  g g  gg       " ++
        "     gg         " ++
        "     g g      g " ++
        "    g   g    g  " ++
        "  gg     gggg   " },
    .{ .code = .fixed_point, .ink = .fixed_point, .letters = "                " ++
        "ggggggg gg gggg " ++
        "gg    ggg  gg gg" ++
        "gg     g   gg gg" ++
        "gggg  ggg  gggg " ++
        "gg   gg gg gg   " ++
        "gg   gg gg gg   " },
    .{ .code = .boolean, .letters = "                " ++
        "  gggggg  ggggg " ++
        "    gg    gg    " ++
        "    gg    gg    " ++
        "    gg    gggg  " ++
        "    gg    gg    " ++
        "    gg    gg    " },
    .{ .code = .cluster, .letters = "             gg " ++
        " ggggg  ggg  gg " ++
        " g   g          " ++
        " ggggg          " ++
        "      gggg   ggg" ++
        "ggg   gggg   g g" ++
        "ggg   gggg   ggg" },
    // TODO: seen only on an array of two dimensions, whose frame the table does not hold.
    .{ .code = .complex_dbl, .letters = "                " ++
        " gg  gggg  gggg " ++
        "gg g gg gg gg gg" ++
        "gg   gg gg gggg " ++
        "gg   gg gg gg gg" ++
        "gg g gg gg gg gg" ++
        " gg  gggg  gggg " },
    .{ .code = .dbl, .letters = "                " ++
        "gggg  gggg  gg  " ++
        "gg gg gg gg gg  " ++
        "gg gg gggg  gg  " ++
        "gg gg gg gg gg  " ++
        "gg gg gg gg gg  " ++
        "gggg  gggg  gggg" },
    .{ .code = .enum_u8, .letters = enum_terminal_glyph },
    .{ .code = .enum_u16, .letters = enum_terminal_glyph },
    .{ .code = .enum_u32, .letters = enum_terminal_glyph },
    .{ .code = .i32, .letters = "                " ++
        "gggg  ggg   ggg " ++
        " gg  gg gg g  gg" ++
        " gg    gg     gg" ++
        " gg     gg   gg " ++
        " gg  gg gg  gg  " ++
        "gggg  ggg  ggggg" },
    .{ .code = .path, .letters = "                " ++
        " ggg            " ++
        " g gg           " ++
        " ggg ggg        " ++
        "        ggg ggg " ++
        "           gg g " ++
        "            ggg " },
    .{ .code = .picture, .letters = "                " ++
        "    g           " ++
        "   g g    gggggg" ++
        "  g   g   g g gg" ++
        " g     g  gg g g" ++
        "ggggggggg g g gg" ++
        "          gggggg" },
    .{ .code = .refnum, .letters = "                " ++
        "     gggg       " ++
        "     g  gg      " ++
        "     g  ggg     " ++
        "     g    g     " ++
        "     g    g     " ++
        "     gggggg     " },
    .{ .code = .sgl, .letters = "                " ++
        " ggg   ggg  gg  " ++
        "gg    gg gg gg  " ++
        " ggg  gg    gg  " ++
        "   gg gg gg gg  " ++
        "gg gg gg gg gg  " ++
        " ggg   gggg gggg" },
    .{ .code = .string, .letters = "                " ++
        "      gg        " ++
        " gg   gg        " ++
        "  gg  gggg   ggg" ++
        " ggg  gg gg gg  " ++
        "g gg  gg gg gg  " ++
        " gggg gggg   ggg" },
    .{ .code = .tag, .letters = "                " ++
        " ggg    g   gg  " ++
        "  g     g  g  g " ++
        "  g    g   g  g " ++
        "  g    g   g  g " ++
        "  g   g    g  g " ++
        " ggg  g     gg  " },
    .{ .code = .u16, .letters = "                " ++
        " gg gg  gg  ggg " ++
        " gg gg ggg gg   " ++
        " gg gg  gg gggg " ++
        " gg gg  gg gg gg" ++
        " gg gg  gg gg gg" ++
        "  ggg  gggg ggg " },
    .{ .code = .u32, .letters = "                " ++
        "gg gg  ggg  ggg " ++
        "gg gg gg ggg  gg" ++
        "gg gg   gg    gg" ++
        "gg gg    gg  gg " ++
        "gg gg gg gg gg  " ++
        " ggg   ggg ggggg" },
    .{ .code = .u64, .letters = "                " ++
        "gg gg  ggg gg gg" ++
        "gg gg gg   gg gg" ++
        "gg gg gggg gg gg" ++
        "gg gg gg ggggggg" ++
        "gg gg gg gg   gg" ++
        " ggg   ggg    gg" },
    .{ .code = .u8, .letters = "                " ++
        "   gg gg  ggg   " ++
        "   gg gg gg gg  " ++
        "   gg gg  ggg   " ++
        "   gg gg gg gg  " ++
        "   gg gg gg gg  " ++
        "    ggg   ggg   " },
    .{ .code = .variant, .letters = "                " ++
        "     ggggggg    " ++
        "     g     g    " ++
        "   ggg     ggg  " ++
        "   ggg     ggg  " ++
        "     g     g    " ++
        "     ggggggg    " },
};

/// DRAFT: The first glyph `terminal_glyphs` gives for `code` and for `ink` or any; null where it gives none.
pub fn terminalGlyph(code: TypeCode, ink: Ink) ?u16 {
    for (terminal_glyphs, 0..) |g, k| {
        if (g.code == code and (g.ink == .none or g.ink == ink)) return @intCast(k);
    }
    return null;
}

/// DRAFT: `color`, 0xRRGGBB, with each channel taken `tone` of the way to white, rounded down.
pub fn towardWhite(color: u32, tone: Tone) u32 {
    var out: u32 = 0;
    for ([3]u5{ 16, 8, 0 }) |shift| {
        const c = color >> shift & 0xff;
        out |= (c + (0xff - c) * tone.part / tone.whole) << shift;
    }
    return out;
}

/// DRAFT: The color `type_colors` gives for `use` of `ink`; null where it gives none.
pub fn typeColor(ink: Ink, use: TypeColor.Use) ?u32 {
    for (type_colors) |t| {
        if (t.ink == ink) return switch (use) {
            .wire => t.wire,
            .terminal => t.terminal,
            .constant => t.constant,
        };
    }
    return null;
}

/// DRAFT: The colors of the pixels of an icon at `depth`, each 0xRRGGBB, by the index a pixel holds.
pub const IconPalette = struct { depth: Icon.Depth, colors: []const u32 };

/// DRAFT: At depth one, 0 is white and 1 black; at four and eight the Mac OS standard palettes, whose eight-bit
/// palette is a cube of six levels of each primary, red slowest, from white, then ramps of ten levels of red,
/// green, blue and gray, then black.
pub const icon_palettes = [_]IconPalette{
    .{ .depth = .one, .colors = &.{ 0xffffff, 0x000000 } },
    .{ .depth = .four, .colors = &.{ 0xffffff, 0xfcf305, 0xff6402, 0xdd0806, 0xf20884, 0x4600a5, 0x0000d4, 0x02abea, 0x1fb714, 0x006411, 0x562c05, 0x90713a, 0xc0c0c0, 0x808080, 0x404040, 0x000000 } },
    .{ .depth = .eight, .colors = &mac_eight_bit },
};

const mac_eight_bit = palette: {
    const levels = 6;
    const level_step = 0x33;
    const cube_len = levels * levels * levels - 1;
    const ramp = [_]u32{ 0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11 };
    var all: [256]u32 = undefined;
    for (all[0..cube_len], 0..) |*c, i| {
        const r: u32 = 0xff - level_step * (i / (levels * levels));
        const g: u32 = 0xff - level_step * (i / levels % levels);
        const b: u32 = 0xff - level_step * (i % levels);
        c.* = r << 16 | g << 8 | b;
    }
    for (ramp, 0..) |v, i| {
        all[cube_len + i] = v << 16;
        all[cube_len + ramp.len + i] = v << 8;
        all[cube_len + 2 * ramp.len + i] = v;
        all[cube_len + 3 * ramp.len + i] = v << 16 | v << 8 | v;
    }
    all[all.len - 1] = 0x000000;
    break :palette all;
};

test icon_palettes {
    const eight = icon_palettes[2].colors;
    try std.testing.expectEqual(0xffffff, eight[0]);
    try std.testing.expectEqual(0xffff00, eight[5]);
    try std.testing.expectEqual(0xccffff, eight[36]);
    try std.testing.expectEqual(0xee0000, eight[215]);
    try std.testing.expectEqual(0x111111, eight[254]);
    try std.testing.expectEqual(0x000000, eight[255]);
    try std.testing.expectEqual(0xdd0806, icon_palettes[1].colors[3]);
    try std.testing.expectEqual(0x000000, icon_palettes[0].colors[1]);
}
