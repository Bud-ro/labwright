//! DRAFT: What the library knows of the front panel and block diagram heaps: the classes of their
//! objects and records, the ids of their fields, and how many bytes a field's number is written in.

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
    connector_terminal = 0x0068,
    call_library = 0x006a,
    call_library_terminal = 0x006b,
    compound_arithmetic = 0x006c,
    compound_arithmetic_terminal = 0x006d,
    root = 0x007e,
    panel_properties = 0x007f,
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
    local_variable = 0x00b6,
    local_variable_terminal = 0x00b7,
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
    tab_pages = 0x00c7,
    tab_page = 0x00c8,
    flat_sequence = 0x00ca,
    sequence_frame_tunnel = 0x00cb,
    express_vi_part = 0x00cc,
    disable_structure = 0x00cd,
    disable_tunnel = 0x00ce,
    sub_panel = 0x00cf,
    waveform_node = 0x00d0,
    waveform_node_terminal = 0x00d1,
    // TODO: also read as legend_item in the front panel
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
    graph_legend = 0x00e7,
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
    // TODO: named only from the shape of its objects
    panel_record0101 = 0x0101,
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
    in_place_node014f = 0x014f,
    in_place_node0150 = 0x0150,
    in_place_node0152 = 0x0152,
    in_place_node0153 = 0x0153,
    in_place_part0154 = 0x0154,
    in_place_terminal0155 = 0x0155,
    in_place_terminal0156 = 0x0156,
    in_place_part0158 = 0x0158,
    in_place_part0159 = 0x0159,
    in_place_part015b = 0x015b,
    math_script_part = 0x015f,
    in_place_terminal0163 = 0x0163,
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

// zlinter-disable field_naming - LabVIEW's own names for its fields, kept as LabVIEW spells them
/// DRAFT: The id of a field of an object.
pub const FieldId = enum(u16) {
    coordX = 0x000,
    coordY = 0x001,
    array_index = 0x015,
    cosmFgColor = 0x020,
    cosmColorB = 0x021,
    shortText = 0x022,
    contentColor = 0x024,
    font_run_list = 0x025,
    rect26 = 0x026,
    fontRunStart = 0x027,
    backgroundColor = 0x028,
    textColor = 0x029,
    plotColor = 0x02a,
    borderColor = 0x02b,
    bounds = 0x02d,
    bufValue = 0x02e,
    clumpNum = 0x03a,
    conId = 0x043,
    conNum = 0x044,
    connectorTM = 0x048,
    type_bounds = 0x04a,
    d_bounds = 0x04c,
    dIdx = 0x04d,
    dcoRef = 0x04f,
    dcoAggRef = 0x050,
    // TODO: named only from the shape of its values
    dcoFiller = 0x051,
    ddoRef = 0x053,
    member_list = 0x055,
    reservedFlag = 0x059,
    flag5A = 0x05a,
    frames = 0x05e,
    doc_bounds = 0x05f,
    dsw = 0x061,
    dyn_bounds = 0x062,
    container64 = 0x064,
    fgColor = 0x06f,
    firstNodeIdx = 0x072,
    formatStyle = 0x074,
    howGrow = 0x089,
    i = 0x08a,
    xnode_terminal_text = 0x08c,
    imageResID = 0x08d,
    index = 0x090,
    inplace = 0x097,
    instrStyle = 0x09a,
    label = 0x09e,
    lastSignalKind = 0x09f,
    path = 0x0a4,
    masterPart = 0x0af,
    method_name = 0x0b6,
    minPaneSize = 0x0b7,
    nRC = 0x0bf,
    nVisItems = 0x0c0,
    nodeName = 0x0c4,
    oMId = 0x0c9,
    oRC = 0x0ca,
    objFlags = 0x0cb,
    omidTypeDesc = 0x0ce,
    origin = 0x0d0,
    p_bounds = 0x0d6,
    paneFlags = 0x0da,
    paramIdx = 0x0dc,
    paramTableOffset = 0x0dd,
    parmIndex = 0x0de,
    partRole = 0x0df,
    partOrder = 0x0e0,
    parts = 0x0e1,
    preferredInstIndex = 0x0e8,
    primIndex = 0x0e9,
    primResID = 0x0ea,
    sizeExtent = 0x0f8,
    menu = 0x0fa,
    shortCount = 0x106,
    signals = 0x108,
    srcDCORef = 0x113,
    stamp = 0x114,
    signalState = 0x115,
    // TODO: named only from the shape of its values
    oleCompoundFile = 0x117,
    // TODO: named only from the texts it holds
    tip_texts = 0x118,
    structColor = 0x119,
    tableFlags = 0x120,
    // TODO: named only from the shape of its values
    tdOffset = 0x127,
    termBMPs = 0x128,
    termBounds = 0x129,
    termHotPoint = 0x12a,
    terminals = 0x12b,
    textRecField = 0x12d,
    typeDescIndex = 0x13a,
    winFlags = 0x144,
    objects = 0x14e,
    termListLength = 0x158,
    refListLength = 0x159,
    hGrowNodeListLength = 0x15a,
    dataTypeDesc = 0x15b,
    totalBounds = 0x163,
    srcRect = 0x164,
    annexDDOFlag = 0x17b,
    // TODO: named only from the shape of its values
    xcontrolVariant = 0x17c,
    cellPosRow = 0x1b2,
    cellPosCol = 0x1b3,
    flags = 0x1b8,
    loopLimitDCORef = 0x1bd,
    maxWordLength = 0x1c0,
    override = 0x1c1,
    overflow = 0x1c2,
    quantize = 0x1c3,
    /// DRAFT: of an In Place Element structure, the objects that each name a pair of its border nodes
    border_node_pairs = 0x1c6,
    /// DRAFT: of a pair of border nodes of an In Place Element structure, the node on the left, which the
    /// value the pair works on enters by
    left_border_node = 0x1c7,
    /// DRAFT: of a pair of border nodes of an In Place Element structure, the node on the right, which the
    /// value leaves by
    right_border_node = 0x1c8,
    poserRef = 0x1cf,
    dataValRefDCORef = 0x1d0,
    tunnelLinkRef = 0x1e2,
    compressedWireTable = 0x1e7,
    ring_values = 0x1ea,
    scaleDMin = 0x1f5,
    scaleDMax = 0x1f6,
    scaleDStart = 0x1f7,
    scaleDIncr = 0x1f8,
    scaleDMinInc = 0x1f9,
    scaleDMultiplier = 0x1fa,
    stdNumMin = 0x220,
    stdNumMax = 0x221,
    stdNumInc = 0x222,
    propItemName = 0x231,
    propItemCode = 0x232,
    dotNetTypeName = 0x23a,
    plot_image_list = 0x242,
    selectDefaultCase = 0x254,
    selectNRightType = 0x255,
    selectRangeList = 0x256,
    // TODO: holds the ranges of a case structure in place of selectRangeList in a few files; where its first two
    // fields are bytes, what they hold is not decoded.
    selectRangeList2 = 0x257,
    selectStringList = 0x258,
    defaultData = 0x25a,
    parForIndexDistribution = 0x25c,
    stateData = 0x25d,
    minButSize = 0x25e,
    parForNumStaticWorkers = 0x263,
    selectSelLabFlags = 0x266,
    constValue = 0x26c,
    debuggingEnabled = 0x271,
    savedSize = 0x275,
    outputInstanceNumberFromP = 0x277,
    tunnelType = 0x27e,
    defaultTunnelType = 0x27f,
    fpgaImplementation = 0x280,
    mouseWheelSupport = 0x286,
    attachedObjectRef = 0x289,
    attachmentRef = 0x28a,
    graph_value_list = 0x28d,
    defaultValueMatchesCtlVI = 0x28f,
    fpgaEnableBoundsMux = 0x291,
    // TODO: named from its use.
    selectorRef = 0x034,
    // TODO: named from its use.
    indexer = 0x094,
    // TODO: named from its use.
    iteration = 0x0a8,
    // TODO: named from its use.
    tunnelRef = 0x0aa,
    // TODO: named from its use.
    leftRegisters = 0x0ab,
    // TODO: named from its use.
    peerRef = 0x0b0,
    // TODO: named from its use.
    sourceNodes = 0x0c3,
    // TODO: named from its use.
    propertyItems = 0x0ed,
    // TODO: named from its use.
    rightRegister = 0x0f7,
    // TODO: named from its use.
    selectorLabel = 0x102,
    // TODO: named from its use.
    sequenceFrames = 0x105,
    // TODO: named from its use.
    shiftRegisters = 0x112,
    // TODO: named from its use.
    tunnels = 0x137,
    // TODO: named from its use.
    condition = 0x1be,
    // TODO: named from its use.
    tunnelConditions = 0x282,
    // TODO: named from its use.
    conditionRef = 0x283,
    _,
};
// zlinter-enable field_naming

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
    /// DRAFT: a value of the object's type: an integer in the fewest bytes that hold it as two's complement,
    /// a float in the bytes of its own width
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

pub const Field = struct { id: FieldId, holds: Holds = .number, width: Width = .fewest };

// TODO: cosmFgColor (0x020) and cosmColorB (0x021) of objects of class 0 hold one byte in 2,080 fields, not read as
// colors; read as colors, their values have high bytes 0x2a to 0x80.
/// DRAFT: The fields of objects that hold other than numbers written in the fewest bytes. A list's items
/// take the declaration of the list's field.
pub const fields = [_]Field{
    .{ .id = .backgroundColor, .holds = .color },
    .{ .id = .borderColor, .holds = .color },
    .{ .id = .bounds, .holds = .rect },
    .{ .id = .bufValue, .holds = .texts },
    .{ .id = .contentColor, .holds = .color },
    .{ .id = .type_bounds, .holds = .rect },
    .{ .id = .d_bounds, .holds = .rect },
    .{ .id = .doc_bounds, .holds = .rect },
    .{ .id = .dyn_bounds, .holds = .rect },
    .{ .id = .fgColor, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x041)), .holds = .boolean },
    .{ .id = .formatStyle, .holds = .text },
    .{ .id = @fromBackingInt(@intCast(0x07a)), .holds = .rect },
    .{ .id = @fromBackingInt(@intCast(0x087)), .holds = .rect },
    .{ .id = @fromBackingInt(@intCast(0x088)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x08b)), .holds = .rect },
    .{ .id = .xnode_terminal_text, .holds = .text },
    .{ .id = .method_name, .holds = .text },
    .{ .id = .minPaneSize, .holds = .point },
    .{ .id = @fromBackingInt(@intCast(0x0b8)), .width = .four },
    .{ .id = .nRC, .holds = .point },
    .{ .id = .nodeName, .holds = .text },
    .{ .id = .path, .holds = .bytes },
    .{ .id = .omidTypeDesc, .holds = .type },
    .{ .id = .oMId, .width = .two },
    .{ .id = .oRC, .holds = .point },
    .{ .id = .origin, .holds = .point },
    .{ .id = .p_bounds, .holds = .rect },
    .{ .id = .plotColor, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x0fe)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x103)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x10d)), .holds = .rect },
    .{ .id = .tip_texts, .holds = .text },
    .{ .id = .structColor, .holds = .color },
    .{ .id = @fromBackingInt(@intCast(0x11d)), .width = .four },
    .{ .id = .termBounds, .holds = .rect },
    .{ .id = .termHotPoint, .holds = .point },
    .{ .id = .typeDescIndex, .holds = .type },
    .{ .id = @fromBackingInt(@intCast(0x13c)), .holds = .boolean },
    .{ .id = .dataTypeDesc, .holds = .type },
    .{ .id = .totalBounds, .holds = .rect },
    .{ .id = .srcRect, .holds = .rect },
    .{ .id = @fromBackingInt(@intCast(0x1d1)), .holds = .boolean },
    .{ .id = .compressedWireTable, .holds = .bytes },
    .{ .id = @fromBackingInt(@intCast(0x1fe)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x203)), .width = .four },
    .{ .id = @fromBackingInt(@intCast(0x204)), .width = .four },
    .{ .id = .stdNumMin, .holds = .typed_least },
    .{ .id = .stdNumMax, .holds = .typed_least },
    .{ .id = .propItemName, .holds = .text },
    .{ .id = .stdNumInc, .holds = .typed_least },
    .{ .id = .defaultData, .holds = .typed_flat },
    .{ .id = .selectStringList, .holds = .text },
    .{ .id = .ring_values, .holds = .typed_least },
    .{ .id = .minButSize, .holds = .point },
    .{ .id = .constValue, .holds = .typed_flat },
    .{ .id = .debuggingEnabled, .holds = .boolean },
    .{ .id = .savedSize, .holds = .rect },
    .{ .id = .outputInstanceNumberFromP, .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x281)), .holds = .boolean },
    .{ .id = .defaultValueMatchesCtlVI, .holds = .boolean },
    .{ .id = .fpgaEnableBoundsMux, .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x292)), .holds = .boolean },
    .{ .id = @fromBackingInt(@intCast(0x299)), .holds = .boolean },
};

/// DRAFT: What an object is, which says which member of `Object.as` it holds.
pub const Kind = enum(u8) { other, frame, wire, node, primitive, sub_vi, variable, call_library, property_node, invoke_node, structure, loop, flat_sequence, case_structure, terminal_holder, terminal, tunnel, shift_register, property_item, label, part, constant, control, dco, pane, arrow, tip_strip };

pub const KindOf = struct { kind: Kind, classes: []const Class };

/// DRAFT: The kind of the objects of each class; an object of a class not named here is of kind `other`.
pub const kinds = [_]KindOf{
    .{ .kind = .frame, .classes = &.{ .frame, .math_script_frame } },
    .{ .kind = .wire, .classes = &.{.signal} },
    .{ .kind = .sub_vi, .classes = &.{ .sub_vi_call, .polymorphic_vi_call, .class_method_call, .class_method_call0124, .strict_static_vi_reference } },
    .{ .kind = .variable, .classes = &.{ .variable, .local_variable, .shared_variable } },
    .{ .kind = .call_library, .classes = &.{.call_library} },
    .{ .kind = .property_node, .classes = &.{.property_node} },
    .{ .kind = .invoke_node, .classes = &.{ .invoke_node, .constructor_node } },
    .{ .kind = .node, .classes = &.{ .source_node, .bundle, .unbundle, .build_array, .index_bundle_cluster_array, .concatenate_strings, .decimate_array, .node0042, .index_array, .array_subset, .formula_node, .bundle_by_name, .convert_unit, .compound_arithmetic, .scan_from_string, .format_into_string, .call_by_reference, .matlab_script_node, .replace_array_subset, .insert_into_array, .delete_from_array, .expression_node, .waveform_node, .event_data_node, .register_for_events, .event_refnum_node, .initialize_array, .reshape_array, .feedback_node, .in_place_node014f, .in_place_node0150, .in_place_node0152, .in_place_node0153, .math_script_sub_vi, .open_variable_connection, .write_variable, .feedback_initializer, .merge_errors, .python_node, .node0189, .node018b, .map_set_node, .matlab_node } },
    .{ .kind = .primitive, .classes = &.{.primitive} },
    .{ .kind = .loop, .classes = &.{ .for_loop, .while_loop } },
    .{ .kind = .flat_sequence, .classes = &.{.flat_sequence} },
    .{ .kind = .structure, .classes = &.{ .stacked_sequence, .disable_structure, .event_structure, .timed_loop, .in_place_element_structure, .math_script_node, .sequence_frame, .xnode, .timed_loop_node } },
    .{ .kind = .case_structure, .classes = &.{.case_structure} },
    .{ .kind = .terminal_holder, .classes = &.{ .terminal_holder, .panel_terminal } },
    .{ .kind = .tunnel, .classes = &.{ .loop_tunnel, .case_tunnel, .disable_tunnel, .sequence_tunnel, .sequence_frame_tunnel, .in_place_border_terminal } },
    .{ .kind = .shift_register, .classes = &.{ .left_shift_register, .right_shift_register, .feedback_initializer_terminal, .feedback_terminal0144, .feedback_terminal0146 } },
    .{ .kind = .terminal, .classes = &.{ .expression_node_terminal, .tunnel_indexer, .iteration_terminal, .conditional_terminal, .count_terminal, .sequence_local, .case_selector_terminal, .primitive_terminal, .sub_vi_terminal, .bundle_terminal, .unbundle_terminal, .build_array_terminal, .index_bundle_cluster_array_terminal, .concatenate_strings_terminal, .decimate_array_terminal, .terminal0043, .index_array_terminal, .array_subset_terminal, .formula_node_terminal, .by_name_terminal, .variable_terminal, .call_library_terminal, .compound_arithmetic_terminal, .property_terminal, .ref_error_terminal, .scan_from_string_terminal, .format_into_string_terminal, .invoke_terminal, .matlab_script_terminal, .local_variable_terminal, .replace_array_subset_terminal, .insert_into_array_terminal, .delete_from_array_terminal, .polymorphic_vi_terminal, .waveform_node_terminal, .event_data_terminal, .event_timeout_terminal, .register_for_events_terminal, .event_refnum_terminal, .timed_loop_terminal, .xnode_terminal, .initialize_array_terminal, .reshape_array_terminal, .math_script_terminal, .shared_variable_terminal, .primitive_cluster_terminal, .in_place_terminal0155, .in_place_terminal0156, .in_place_terminal0163, .parallel_instances_terminal, .variable_connection_terminal, .merge_errors_terminal, .for_loop_conditional_terminal, .python_terminal, .terminal018c, .map_set_terminal, .matlab_terminal, .terminal018a, .feedback_initializer_part } },
    .{ .kind = .property_item, .classes = &.{.property_item} },
    .{ .kind = .label, .classes = &.{.text_label} },
    .{ .kind = .part, .classes = &.{ .chrome, .control_part, .terminal_cluster, .item_list, .numeric_display, .case_selector_label } },
    .{ .kind = .constant, .classes = &.{.constant} },
    .{ .kind = .control, .classes = &.{ .icon_constant, .boolean, .numeric, .string, .array, .cluster, .refnum, .color_box, .enum_ring, .slide, .gauge, .path, .graph, .picture, .type_definition, .io_name, .automation_refnum, .combo_box, .waveform, .variant, .tab_control, .sub_panel, .time_stamp, .table, .waveform00e2, .listbox, .image, .radio_buttons, .xcontrol, .object_refnum, .enum014c, .set, .map, .graph_legend } },
    .{ .kind = .dco, .classes = &.{.dco} },
    .{ .kind = .pane, .classes = &.{.pane} },
    .{ .kind = .arrow, .classes = &.{.attachment_arrow} },
    .{ .kind = .tip_strip, .classes = &.{.tip_strip} },
};

const max_class = 1 << 9;

const kind_of = table: {
    @setEvalBranchQuota(1 << 12);
    var all: [max_class]Kind = @splat(.other);
    for (kinds) |k| {
        for (k.classes) |c| {
            if (all[@backingInt(c)] != .other) @compileError("a class is of two kinds: " ++ @tagName(c));
            all[@backingInt(c)] = k.kind;
        }
    }
    break :table all;
};

/// DRAFT: The kind of the objects of `class`.
pub fn kindOf(class: Class) Kind {
    return if (@backingInt(class) < max_class) kind_of[@backingInt(class)] else .other;
}

/// DRAFT: A LabVIEW release, major then minor.
pub const Release = struct { major: u8, minor: u8 };

/// DRAFT: A field that LabVIEW writes on the objects of `classes` whatever its value, in files that a
/// release from `from` and before `before` saved. Every other field it writes only where its value differs
/// from its default, which the member that holds it declares.
pub const Always = struct { field: FieldId, classes: []const Class, from: Release = .{ .major = 0, .minor = 0 }, before: Release = .{ .major = 255, .minor = 0 } };

pub const always = [_]Always{
    .{ .field = .bounds, .classes = &.{ .panel_root, .terminal_cluster, .source_node, .tab_pages, .control_group } },
    .{ .field = .bounds, .classes = &.{.connector_terminal}, .before = .{ .major = 8, .minor = 6 } },
    .{ .field = .objects, .classes = &.{ .frame, .pane } },
    .{ .field = .signals, .classes = &.{.frame} },
    .{ .field = .terminals, .classes = &.{ .source_node, .signal, .while_loop, .disable_structure, .sequence_frame, .in_place_element_structure, .stacked_sequence } },
    .{ .field = .origin, .classes = &.{.pane}, .before = .{ .major = 8, .minor = 6 } },
    .{ .field = .selectStringList, .classes = &.{.case_structure}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .selectRangeList, .classes = &.{.case_structure}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .constValue, .classes = &.{.constant}, .from = .{ .major = 10, .minor = 0 } },
    .{ .field = .tunnels, .classes = &.{ .case_structure, .disable_structure, .event_structure, .for_loop, .while_loop, .in_place_element_structure, .sequence_frame, .stacked_sequence, .timed_loop, .timed_loop_node, .xnode } },
    .{ .field = .shiftRegisters, .classes = &.{ .for_loop, .while_loop } },
    .{ .field = .tunnelConditions, .classes = &.{ .for_loop, .while_loop }, .from = .{ .major = 12, .minor = 0 } },
};

/// DRAFT: The classes of the nodes that sit on the border of an In Place Element structure, held by its frame.
pub const border_nodes = [_]Class{ .in_place_node014f, .in_place_node0150, .in_place_node0152, .in_place_node0153 };

/// DRAFT: The fields LabVIEW writes only where their value differs from the default value of the object's type.
pub const type_defaulted = [_]FieldId{.defaultData};

/// DRAFT: A field that LabVIEW writes on the objects of `classes` in place of `field`, which it then leaves out
/// whatever `always` says.
pub const Replacement = struct { field: FieldId, by: FieldId, classes: []const Class };

pub const replacements = [_]Replacement{
    .{ .field = .selectRangeList, .by = .selectRangeList2, .classes = &.{.case_structure} },
};

/// DRAFT: A field whose value LabVIEW holds in the data space on the objects of `classes`, in files that a release
/// before `before` saved: the object's tdOffset names the entry of the data space of id 0 that holds it, and the
/// field is written with no bytes or not at all.
pub const DataSpaceHeld = struct { field: FieldId, classes: []const Class, before: Release };

pub const data_space_held = [_]DataSpaceHeld{
    .{ .field = .constValue, .classes = &.{.constant}, .before = .{ .major = 10, .minor = 0 } },
    .{ .field = .defaultData, .classes = &.{.dco}, .before = .{ .major = 10, .minor = 0 } },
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
    .conId,             .objFlags,                 unnamed(0x08b),       unnamed(0x087),    unnamed(0x07a),           unnamed(0x07c),          unnamed(0x0d5),     .dcoRef,
    .partRole,          .partOrder,                .masterPart,          .howGrow,          unnamed(0x0f5),           .sequenceFrames,         unnamed(0x10d),     unnamed(0x11c),
    unnamed(0x0ba),     unnamed(0x0e5),            unnamed(0x049),       .terminals,        .label,                   .bounds,                 unnamed(0x088),     .parts,
    unnamed(0x0c6),     unnamed(0x0c5),            .paneFlags,           .minPaneSize,      .shortCount,              .clumpNum,               .signalState,       unnamed(0x134),
    unnamed(0x02c),     unnamed(0x111),            .winFlags,            .p_bounds,         .d_bounds,                .origin,                 .doc_bounds,        .instrStyle,
    .plotColor,         unnamed(0x0b8),            unnamed(0x0e3),       unnamed(0x0fe),    unnamed(0x147),           .objects,                unnamed(0x07b),     .sourceNodes,
    .signals,           unnamed(0x155),            unnamed(0x156),       .refListLength,    .hGrowNodeListLength,     .sizeExtent,             unnamed(0x0fb),     .menu,
    unnamed(0x165),     unnamed(0x166),            unnamed(0x172),       unnamed(0x171),    unnamed(0x174),           unnamed(0x175),          unnamed(0x176),     unnamed(0x177),
    unnamed(0x173),     unnamed(0x17a),            .annexDDOFlag,        unnamed(0x196),    unnamed(0x197),           unnamed(0x19b),          unnamed(0x1a6),     unnamed(0x075),
    .left_border_node,  .right_border_node,        unnamed(0x1d1),       unnamed(0x1d3),    unnamed(0x1d6),           .compressedWireTable,    .lastSignalKind,    .flag5A,
    unnamed(0x054),     .primResID,                unnamed(0x107),       .typeDescIndex,    .dsw,                     .dcoFiller,              .omidTypeDesc,      .termBounds,
    unnamed(0x03c),     .tunnelRef,                .termHotPoint,        unnamed(0x05b),    .i,                       .indexer,                .peerRef,           .paramIdx,
    .primIndex,         .parmIndex,                .inplace,             .termBMPs,         .leftRegisters,           unnamed(0x0d1),          .rightRegister,     unnamed(0x126),
    unnamed(0x13e),     unnamed(0x145),            .dataTypeDesc,        unnamed(0x1b1),    unnamed(0x1bf),           .maxWordLength,          .override,          .overflow,
    .quantize,          .tunnelLinkRef,            unnamed(0x1e4),       .propItemName,     .propItemCode,            unnamed(0x237),          unnamed(0x238),     unnamed(0x239),
    .dotNetTypeName,    unnamed(0x23b),            unnamed(0x25f),       unnamed(0x260),    unnamed(0x262),           unnamed(0x26a),          unnamed(0x26b),     unnamed(0x272),
    unnamed(0x273),     unnamed(0x276),            .connectorTM,         .type_bounds,      unnamed(0x06b),           unnamed(0x069),          .paramTableOffset,  unnamed(0x063),
    unnamed(0x07d),     .preferredInstIndex,       unnamed(0x099),       .tunnels,          .dIdx,                    .frames,                 .structColor,       .selectorRef,
    .selectorLabel,     unnamed(0x104),            .border_node_pairs,   unnamed(0x1e8),    .iteration,               .loopLimitDCORef,        .condition,         .shiftRegisters,
    .selectDefaultCase, .selectNRightType,         .selectRangeList,     .selectRangeList2, .selectStringList,        .tunnelType,             .defaultTunnelType, unnamed(0x281),
    .tunnelConditions,  unnamed(0x052),            unnamed(0x047),       .dcoAggRef,        unnamed(0x08e),           unnamed(0x0a2),          unnamed(0x0bb),     unnamed(0x0b9),
    unnamed(0x0d4),     unnamed(0x0a9),            unnamed(0x0d3),       unnamed(0x0e4),    .nodeName,                unnamed(0x077),          unnamed(0x030),     .path,
    .oMId,              .srcDCORef,                unnamed(0x12e),       unnamed(0x12f),    unnamed(0x130),           .rect26,                 unnamed(0x0fd),     unnamed(0x152),
    unnamed(0x153),     unnamed(0x154),            unnamed(0x0a1),       unnamed(0x058),    unnamed(0x1a0),           unnamed(0x1a1),          unnamed(0x1a2),     unnamed(0x1a3),
    .poserRef,          unnamed(0x1c9),            .dataValRefDCORef,    unnamed(0x25b),    .parForIndexDistribution, .parForNumStaticWorkers, .debuggingEnabled,  .outputInstanceNumberFromP,
    unnamed(0x278),     unnamed(0x279),            unnamed(0x223),       unnamed(0x224),    unnamed(0x225),           unnamed(0x226),          unnamed(0x227),     .conditionRef,
    .mouseWheelSupport, unnamed(0x039),            unnamed(0x03b),       .ddoRef,           .member_list,             unnamed(0x068),          unnamed(0x085),     .method_name,
    unnamed(0x0b5),     unnamed(0x09c),            .nRC,                 .oRC,              unnamed(0x0d9),           unnamed(0x0db),          unnamed(0x0e6),     .propertyItems,
    unnamed(0x0ec),     .stamp,                    .oleCompoundFile,     unnamed(0x11a),    unnamed(0x11e),           .tableFlags,             unnamed(0x092),     .tdOffset,
    .cosmFgColor,       .conNum,                   unnamed(0x057),       unnamed(0x041),    .dyn_bounds,              unnamed(0x076),          unnamed(0x086),     unnamed(0x03f),
    unnamed(0x0d8),     .shortText,                .font_run_list,       unnamed(0x11d),    unnamed(0x12c),           unnamed(0x078),          unnamed(0x079),     unnamed(0x132),
    unnamed(0x04e),     unnamed(0x071),            unnamed(0x139),       unnamed(0x0be),    .cosmColorB,              unnamed(0x13c),          .termListLength,    unnamed(0x15e),
    unnamed(0x101),     unnamed(0x124),            unnamed(0x157),       unnamed(0x161),    unnamed(0x103),           .borderColor,            .totalBounds,       .srcRect,
    unnamed(0x150),     .xcontrolVariant,          unnamed(0x116),       unnamed(0x179),    unnamed(0x14d),           .xnode_terminal_text,    .imageResID,        .fgColor,
    .backgroundColor,   .firstNodeIdx,             unnamed(0x0ff),       unnamed(0x100),    unnamed(0x0fc),           .textRecField,           .formatStyle,       .index,
    .bufValue,          .nVisItems,                unnamed(0x15d),       unnamed(0x199),    unnamed(0x1e6),           unnamed(0x042),          unnamed(0x13f),     unnamed(0x1ca),
    unnamed(0x1cb),     unnamed(0x06c),            unnamed(0x1cc),       unnamed(0x1cd),    unnamed(0x1ce),           unnamed(0x1f0),          .scaleDMin,         .scaleDMax,
    .scaleDStart,       .scaleDIncr,               .scaleDMinInc,        .scaleDMultiplier, unnamed(0x1fb),           unnamed(0x1fc),          unnamed(0x1fd),     unnamed(0x1fe),
    unnamed(0x1ff),     unnamed(0x200),            unnamed(0x201),       unnamed(0x202),    unnamed(0x203),           unnamed(0x204),          unnamed(0x205),     unnamed(0x209),
    unnamed(0x20a),     unnamed(0x218),            unnamed(0x219),       unnamed(0x21b),    unnamed(0x21c),           unnamed(0x21d),          unnamed(0x21e),     unnamed(0x21f),
    .stdNumMin,         .stdNumMax,                .stdNumInc,           unnamed(0x023),    unnamed(0x0d2),           unnamed(0x095),          unnamed(0x0f4),     .ring_values,
    unnamed(0x1eb),     unnamed(0x0b4),            unnamed(0x22a),       unnamed(0x22b),    unnamed(0x22c),           unnamed(0x22d),          unnamed(0x22e),     unnamed(0x22f),
    unnamed(0x230),     unnamed(0x233),            unnamed(0x234),       unnamed(0x235),    unnamed(0x236),           unnamed(0x23c),          unnamed(0x23d),     unnamed(0x23e),
    unnamed(0x23f),     unnamed(0x240),            unnamed(0x241),       .plot_image_list,  unnamed(0x243),           unnamed(0x244),          unnamed(0x245),     unnamed(0x246),
    unnamed(0x247),     unnamed(0x248),            unnamed(0x249),       unnamed(0x24a),    unnamed(0x24b),           unnamed(0x24c),          unnamed(0x24d),     unnamed(0x24e),
    unnamed(0x259),     .stateData,                unnamed(0x16c),       unnamed(0x16d),    .minButSize,              unnamed(0x261),          unnamed(0x19a),     unnamed(0x1aa),
    unnamed(0x264),     .selectSelLabFlags,        .constValue,          unnamed(0x26e),    .savedSize,               unnamed(0x045),          unnamed(0x09d),     unnamed(0x27c),
    unnamed(0x27d),     .fpgaImplementation,       unnamed(0x287),       unnamed(0x288),    .attachedObjectRef,       .attachmentRef,          unnamed(0x28c),     .graph_value_list,
    unnamed(0x28e),     .defaultValueMatchesCtlVI, .fpgaEnableBoundsMux, unnamed(0x215),    unnamed(0x216),           unnamed(0x217),          .defaultData,       unnamed(0x292),
    unnamed(0x228),     unnamed(0x268),            unnamed(0x296),       unnamed(0x299),    unnamed(0x29a),           unnamed(0x29b),          unnamed(0x29c),     unnamed(0x1b9),
    unnamed(0x1f2),     unnamed(0x1f3),            unnamed(0x1f4),       unnamed(0x0a6),    unnamed(0x082),           unnamed(0x11f),          unnamed(0x206),     unnamed(0x207),
    unnamed(0x208),     unnamed(0x20c),            unnamed(0x20d),       unnamed(0x20e),    unnamed(0x20f),           unnamed(0x135),          unnamed(0x083),     unnamed(0x210),
    unnamed(0x211),     unnamed(0x212),            unnamed(0x213),       unnamed(0x214),
};

/// DRAFT: A field that the objects of `classes` write just before or just after another, not where
/// `order` puts it.
pub const Placement = struct {
    classes: []const Class,
    field: FieldId,
    side: Side,
    of: FieldId,

    pub const Side = enum(u8) { before, after };
};

pub const placements = [_]Placement{
    .{ .classes = &.{ .numeric, .slide, .enum_ring }, .field = .dsw, .side = .before, .of = unnamed(0x054) },
    .{ .classes = &.{.panel_terminal}, .field = .label, .side = .after, .of = unnamed(0x088) },
    .{ .classes = &.{.list_item}, .field = .label, .side = .after, .of = unnamed(0x0c5) },
    .{ .classes = &.{.property_terminal}, .field = unnamed(0x0ec), .side = .before, .of = .propertyItems },
    .{ .classes = &.{.local_variable}, .field = .ddoRef, .side = .before, .of = .oMId },
    .{ .classes = &.{.xcontrol}, .field = unnamed(0x179), .side = .before, .of = unnamed(0x116) },
    .{ .classes = &.{.property_item}, .field = .tdOffset, .side = .before, .of = .typeDescIndex },
};

/// DRAFT: A kind of record the model holds in a struct of its own: the struct declares the kind as `record`
/// and names its members as `recordSpec(kind).ids` names the fields.
pub const RecordKind = enum(u8) { text, font_run, case_range };

/// DRAFT: The class of the records of a kind, the ids of their fields, and the fields LabVIEW writes whatever
/// their value. LabVIEW writes the fields of these records in ascending order of id.
pub const RecordSpec = struct { class: u16, ids: type, always: []const u16 = &.{} };

pub fn recordSpec(comptime kind: RecordKind) RecordSpec {
    return switch (kind) {
        .text => .{ .class = 0x001, .ids = TextFieldId, .always = &.{ 0x021, 0x024 } },
        .font_run => .{ .class = 0x000, .ids = FontRunFieldId },
        .case_range => .{ .class = 0x3a2, .ids = CaseRangeFieldId, .always = &.{ 0x01f, 0x020, 0x021, 0x022, 0x023 } },
    };
}

// zlinter-disable field_naming - a field is named as the member of the model that holds it
pub const TextFieldId = enum(u16) { unknown_20 = 0x020, mode = 0x021, text = 0x022, bounds = 0x023, backgroundColor = 0x024, runs = 0x025 };
pub const FontRunFieldId = enum(u16) { start = 0x027, font = 0x028, color = 0x029 };
pub const CaseRangeFieldId = enum(u16) { low = 0x01f, high = 0x020, lowBound = 0x021, highBound = 0x022, frame = 0x023 };
// zlinter-enable field_naming

pub const RecordField = struct { class: Class, id: FieldId, holds: Holds = .number, width: Width = .fewest };

fn record(class: u16, id: u16, holds: Holds, width: Width) RecordField {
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
    record(0x38a, 0x020, .text, .fewest),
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
    pub fn number(code: TypeCode) Number {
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
    pub fn family(code: TypeCode) Family {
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

    /// DRAFT: Which member of `Type.as` a type of the code holds.
    pub fn shape(code: TypeCode) Shape {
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

/// DRAFT: How a number of a numeric type is held.
pub const Number = enum(u8) { none, i8, i16, i32, i64, u8, u16, u32, u64, single, double, extended, complex_single, complex_double, complex_extended };

/// DRAFT: The family of values a type holds, as `TypeCode.family` gives it.
pub const Family = enum(u8) { other, void, integer, float, complex, fixed_point, enumeration, boolean, string, path, picture, array, cluster, variant, refnum, function, typedef, tag };

/// DRAFT: What a type holds beyond its code and label.
pub const Shape = enum(u8) { none, numeric, unit, enumeration, string, poly, tag, array, cluster, function, measure, refnum, pointer, block, block_of, typedef, fixed_point, unknown };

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
            .generic, .byte_stream, .device, .occurrence, .tcp_connection, .menu, .imaq, .data_socket, .udp_connection, .irda_connection, .callback, .bluetooth_connection, .tdms_file, _ => .{},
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

/// DRAFT: A built-in function: the primResID of its nodes and its name.
pub const Primitive = struct { id: u32, name: []const u8 };

/// DRAFT: Ascending by id.
pub const primitives = [_]Primitive{
    .{ .id = 1045, .name = "Complex To Polar" }, // TODO: named from its icon
    .{ .id = 1046, .name = "Re/Im To Complex" }, // TODO: named from its icon
    .{ .id = 1050, .name = "Add" }, // TODO: named from the ids of its neighbors
    .{ .id = 1051, .name = "Subtract" },
    .{ .id = 1052, .name = "Multiply" },
    .{ .id = 1053, .name = "Divide" },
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
    .{ .id = 1075, .name = "Round Toward -Infinity" },
    .{ .id = 1076, .name = "Round Toward +Infinity" },
    .{ .id = 1077, .name = "Path To String" },
    .{ .id = 1078, .name = "String To Path" },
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

// TODO: measured from the wires of the corpus; whether a connector pattern gives these offsets is not known.
/// DRAFT: Where the termBounds of the terminals of a built-in function count from in its node, along one axis,
/// for the functions whose terminals do not span their icon: `at` pixels from the node's top or left. The
/// terminals of every other function lie in a box centered in the node, a pixel nearer its bottom right where
/// the box leaves an odd count of pixels.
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
    .{ .id = 5567, .axis = .v, .at = 1 },
    .{ .id = 8016, .axis = .v, .at = 0 },
    .{ .id = 8018, .axis = .v, .at = 0 },
    .{ .id = 8401, .axis = .v, .at = 0 },
    .{ .id = 8402, .axis = .v, .at = 0 },
    .{ .id = 23059, .axis = .v, .at = 5 },
};

/// DRAFT: A resource tag and what its resources hold, in words a tool can show for a resource it does not decode.
pub const TagName = struct { tag: [4]u8, name: []const u8 };

/// DRAFT: Ascending by tag.
pub const tag_names = [_]TagName{
    .{ .tag = "ADir".*, .name = "LLB directory" },
    // TODO: the count of the links of the block diagram's list, then a word per link, 0 or 1; not decoded.
    .{ .tag = "BDEx".*, .name = "words per link of the block diagram" },
    .{ .tag = "BDHP".*, .name = "block diagram, in a form of LabVIEW 7.0" },
    .{ .tag = "BDHb".*, .name = "block diagram" },
    // TODO: a word that counts the bytes after it; the nodes of a heap as FPHb holds them, but that no attribute 0xfd
    // holds a value and 0xf8 stands for a uid of none; then a half-word per object or reference that keeps its uid
    // apart (attribute 0xfd alone) and four per number of no bytes of ids 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f,
    // 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 and 0x164, which half-word is whose not known; then a word that
    // counts the bytes of the half-words. No object is decoded from it.
    .{ .tag = "BDHc".*, .name = "block diagram, in the compact form" },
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
    // TODO: of a palette, Pascal strings after a word that counts them, file names of VIs among them; not decoded.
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
    // TODO: framed as BDHc is; no object is decoded from it.
    .{ .tag = "FPHc".*, .name = "front panel, in the compact form" },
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
