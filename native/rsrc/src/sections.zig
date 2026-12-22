//! DRAFT: The bodies of the sections the reader decodes, one row struct per kind of section and its parts.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Ref = lw.Ref;
const Optional = lw.Optional;
const Run = lw.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span.Text;
const BytesSpan = lw.Span.Bytes;
const Undecoded = lw.Span.Undecoded;
const Classed = lw.Span.Classed;
const Reserved = schema.Reserved;
const FloatBits = schema.FloatBits;
const Fourcc = lw.Fourcc;
const VersionWord = lw.VersionWord;

/// DRAFT: A section made of texts.
pub const TextBlock = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: by form
    value: u32,
    /// DRAFT: by form
    text: TextSpan,
    /// DRAFT: by form
    texts: Run(.text),
    /// DRAFT: by form
    words: Run(.word),
    /// DRAFT: how many zero bytes follow the text
    slack: u32,
    /// DRAFT: what follows the structure the form describes
    rest: Undecoded,

    pub const meta: Meta(TextBlock) = .{
        .table = .text_block,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(TextBlock, .value, .form, &.{ .{ .when = .path, .is = .int }, .{ .when = .bookmarks, .is = .int } }, .nothing),
        },
    };

    /// DRAFT: How a text block is written. The comment of each form says what lw_text_block's fields hold.
    pub const Form = enum(u32) {
        /// DRAFT: text: one Pascal string, a length byte and the text
        pascal,
        /// DRAFT: text: a u32 length and the text. slack: the zero bytes after it
        counted,
        /// DRAFT: a PTH0 path. value: its path type. texts: its components
        path,
        /// DRAFT: texts: a u32 count and one Pascal string per text
        list,
        /// DRAFT: the conditional-compilation symbols a VI was saved against, each name paired with its value:
        /// LabVIEW's own TARGET_TYPE, TARGET_BITNESS, RUN_TIME_ENGINE and OS, or ones a project defines.
        /// A u32 count, then that many names and that many values, each a u32 length and text. texts:
        /// the names, then the values
        symbols,
        /// DRAFT: two counted tables of entries, each a u32 length and text; the first table's entries are
        /// each led by two words, the second's by one. value: the first table's entry count. words: the
        /// leading words in file order. texts: the entries' texts in file order
        bookmarks,
        /// DRAFT: texts: a u32 count and one 256-byte field per text, a Pascal string and zero fill
        slots,
        /// DRAFT: a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it, a u16
        /// path type and a u16-counted list of Pascal strings. words: per path, its type and its
        /// component count. texts: the components in file order
        paths,
        /// DRAFT: texts: each a u32 length and the text, to the end of the section
        counted_list,
        /// DRAFT: texts: a u16 count and one Pascal string per text
        short_list,
    };
};

/// DRAFT: A section made of numbers: tables of object ids, small fixed records, counted lists.
pub const NumberBlock = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: by form
    value: u32,
    words: Run(.word),
    /// DRAFT: by form
    records: Run(.number_record),
    /// DRAFT: what follows the numbers the form describes
    rest: Undecoded,

    pub const meta: Meta(NumberBlock) = .{
        .table = .number_block,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(NumberBlock, .value, .form, &.{.{ .when = .zeros, .is = .int }}, .nothing),
        },
    };

    /// DRAFT: How a number block is written. The comment of each form says what lw_number_block's fields hold.
    pub const Form = enum(u32) {
        /// DRAFT: words: big-endian u32 words from the start of the body; rest follows them
        words,
        /// DRAFT: a big-endian u32 count, then words: that many big-endian u32 words
        counted,
        /// DRAFT: words: big-endian u16 numbers that fill the body
        halves,
        /// DRAFT: a little-endian u16 count, then words: that many little-endian u16 numbers
        little_counted,
        /// DRAFT: a big-endian u32 count, then records: that many lw_number_record of two big-endian u32 words
        /// and a byte
        records,
        /// DRAFT: a big-endian u32 count, then records: that many lw_number_record of a lead byte
        /// (lw_number_scope) and, unless the lead closes a scope, a big-endian u32 word
        scopes,
        /// DRAFT: value: how many zero bytes lead the body; rest follows them
        zeros,
        /// DRAFT: words: the bytes that fill the body
        bytes,
        /// DRAFT: words: little-endian u32 words from the start of the body; rest follows them
        little_words,
    };
};

/// DRAFT: One record of a number block of form LW_NUMBER_FORM_RECORDS or LW_NUMBER_FORM_SCOPES.
pub const NumberRecord = extern struct {
    /// DRAFT: the first word. LW_NUMBER_FORM_RECORDS: never less than the previous record's.
    /// LW_NUMBER_FORM_SCOPES: the word after the lead; zero after LW_NUMBER_SCOPE_CLOSE
    word: u32,
    /// DRAFT: LW_NUMBER_FORM_RECORDS: the second word. LW_NUMBER_FORM_SCOPES: zero
    unknown_4: u32,
    /// DRAFT: LW_NUMBER_FORM_RECORDS: the byte after the two words. LW_NUMBER_FORM_SCOPES: zero
    unknown_8: u8,
    /// DRAFT: LW_NUMBER_FORM_SCOPES: the lead. LW_NUMBER_FORM_RECORDS: LW_NUMBER_SCOPE_NONE
    scope: Scope,
    reserved: Reserved(u16),

    pub const meta: Meta(NumberRecord) = .{
        .table = .number_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_4, .unknown_8 },
        .placed_fields = true,
    };

    /// DRAFT: The lead byte of a record of form LW_NUMBER_FORM_SCOPES. The records that open and close scopes nest
    /// as brackets.
    pub const Scope = enum(u8) {
        /// DRAFT: no lead: a record of form LW_NUMBER_FORM_RECORDS
        none,
        /// DRAFT: a word follows
        item,
        /// DRAFT: a word follows; opens a scope
        open,
        /// DRAFT: no word follows; closes the scope opened last
        close,
    };
};

/// DRAFT: A section of 16-byte digests. What a digest is computed from is not established. The first digest of
/// a BDPW section is observed to be the MD5 digest of no bytes in most files.
pub const Digest = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: LW_DIGEST_FORM_VERSIONED: the version word
    version: u32,
    /// DRAFT: the first 16-byte digest
    digest: Classed,
    /// DRAFT: the second 16-byte digest; empty when the section holds one
    second: Classed,
    /// DRAFT: the third 16-byte digest; empty when the section holds fewer
    third: Classed,
    /// DRAFT: what follows the third digest
    rest: Undecoded,

    pub const meta: Meta(Digest) = .{
        .table = .digest,
        .layer = .stored,
        .placed_fields = true,
    };

    /// DRAFT: How a digest section is written.
    pub const Form = enum(u32) {
        /// DRAFT: the digests alone
        plain,
        /// DRAFT: a little-endian u32 version, then the digests
        versioned,
    };
};

/// DRAFT: A version record: the version of LabVIEW that saved the file, or of a part of it.
pub const Version = extern struct {
    section: Ref(.section),
    version: VersionWord,
    region: u16,
    reserved: Reserved(u16),
    /// DRAFT: the version as text
    version_text: TextSpan,
    /// DRAFT: the record's second text, after the version text
    info_text: TextSpan,
    /// DRAFT: what follows the two texts
    rest: Undecoded,

    pub const meta: Meta(Version) = .{
        .table = .version,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: The save record: a version word, the VI's kind, its settings and its status bits.
pub const SaveRecord = extern struct {
    section: Ref(.section),
    /// DRAFT: the version that saved the record, with a patch digit of 0. It is not the full version that
    /// saved the file, which the row lw_summary.version_row names holds
    version: VersionWord,
    status_flags: StatusFlags,
    option_flags: OptionFlags,
    /// DRAFT: further option bits
    flags_12: u32,
    /// DRAFT: state bits, some with a role not known
    state_flags: StateFlags,
    unknown_28: u32,
    execution_system: ExecutionSystem,
    /// DRAFT: the front panel's grid size in pixels
    panel_grid: u32,
    /// DRAFT: the block diagram's grid size in pixels
    diagram_grid: u32,
    unknown_16: u16,
    /// DRAFT: window bits, some with a role not known
    window_flags: WindowFlags,
    /// DRAFT: the toolbar buttons hidden, and bits with a role not known
    hidden_button_flags: HiddenButtonFlags,
    /// DRAFT: front-panel bits, some with a role not known
    panel_flags: PanelFlags,
    priority: Priority,
    kind: Kind,
    /// DRAFT: the region code of the LabVIEW version that saved the file, as the version section of id 4
    /// gives it
    region: u16,
    /// DRAFT: the style of new controls
    control_style: ControlStyle,
    /// DRAFT: a word, observed to be zero or four printable characters
    unknown_40: u32,
    /// DRAFT: the same word again
    unknown_44: u32,
    unknown_48: u32,
    /// DRAFT: 16 bytes: a version-4 GUID, in Microsoft's byte order or in big-endian order, or 16 zero
    /// bytes, in every file but a few
    unknown_52: BytesSpan,
    /// DRAFT: 16 bytes of the same form as unknown_52
    unknown_80: BytesSpan,
    /// DRAFT: the 16-byte digest at offset 96; empty when the record ends there. It is observed to be the
    /// MD5 digest of no bytes, also in files whose BDPW digest is not, so it is not the block-diagram
    /// password
    digest_96: Classed,
    /// DRAFT: which of the fields below follow digest_96
    tail_form: TailForm,
    unknown_112: u32,
    unknown_116: u32,
    /// DRAFT: LW_SAVE_TAIL_FORM_GUID_BYTE: the byte at offset 136. LW_SAVE_TAIL_FORM_GUID_WORDS and
    /// LW_SAVE_TAIL_FORM_DIGEST: the word there
    unknown_136: u32,
    unknown_140: u32,
    /// DRAFT: the 16 bytes at offset 120, of the same form as unknown_52
    unknown_120: BytesSpan,
    /// DRAFT: LW_SAVE_TAIL_FORM_DIGEST: the 16 bytes at offset 144, a digest. Some records are observed to
    /// hold the MD5 digest of no bytes, and others 16 zero bytes
    digest_144: Classed,
    /// DRAFT: LW_SAVE_TAIL_FORM_OTHER: what follows digest_96
    rest: Undecoded,

    pub const meta: Meta(SaveRecord) = .{
        .table = .save_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_28, .unknown_16, .unknown_40, .unknown_44, .unknown_48, .unknown_52, .unknown_80, .unknown_112, .unknown_116, .unknown_136, .unknown_140, .unknown_120 },
        .placed_fields = true,
    };

    /// DRAFT: Bits of lw_save_record.status_flags: settings of the VI, the broken state recorded when it was saved,
    /// and the edition that saved it. A bit without a comment is named, and its meaning is not established
    /// beyond the name.
    pub const StatusFlags = packed struct(u32) {
        bad_signal: bool = false,
        bad_node: bool = false,
        bad_sub_vi_link: bool = false,
        bad_sub_vi: bool = false,
        not_reservable: bool = false,
        /// DRAFT: several instances of the VI may run in parallel
        reentrant: bool = false,
        /// DRAFT: close the front panel after the VI runs, if it was closed before the call
        close_after_call: bool = false,
        pooled_reentrancy: bool = false,
        load_panel: bool = false,
        no_diagram: bool = false,
        show_panel_on_load: bool = false,
        dynamic_dispatch: bool = false,
        /// DRAFT: suspend when called
        breakpoint_set: bool = false,
        /// DRAFT: observed set in every file whose BDPW section's first digest is not the MD5 digest of no
        /// bytes, and in others; not every file it is set in has an owning library, and its meaning is
        /// not established
        library_protected: bool = false,
        run_on_open: bool = false,
        show_panel_on_call: bool = false,
        bad_compile: bool = false,
        /// DRAFT: a subroutine-priority VI; priority is then LW_VI_PRIORITY_SUBROUTINE
        subroutine: bool = false,
        record_data_space: bool = false,
        compiler_bug: bool = false,
        typedef: bool = false,
        strict_typedef: bool = false,
        bad_data_display_object: bool = false,
        control_edit_changed: bool = false,
        save_parallel: bool = false,
        /// DRAFT: the owning library has a problem that stops the VI running
        library_issues_no_run: bool = false,
        allow_auto_preallocation: bool = false,
        /// DRAFT: saved by an evaluation copy: its pictures carry a watermark
        evaluation: bool = false,
        /// DRAFT: saved by a student copy: its pictures carry a watermark
        student: bool = false,
        has_insane_items: bool = false,
        property_type_issues: bool = false,
        broken_polymorphic_vi: bool = false,
    };

    /// DRAFT: Bits of lw_save_record.option_flags. A bit's meaning is not established beyond its name, except where
    /// its comment says more.
    pub const OptionFlags = packed struct(u32) {
        tagged_and_not_edited: bool = false,
        hide_instance_vi_caption: bool = false,
        /// DRAFT: hidden from the hierarchy window and the lists of unopened sub-VIs
        system_vi: bool = false,
        visible_vi: bool = false,
        debug_window_vi: bool = false,
        template_mask: bool = false,
        /// DRAFT: transactions are disabled: the VI is a template
        suppress_transaction: bool = false,
        /// DRAFT: a dynamic-dispatch VI that always calls its parent
        always_calls_parent: bool = false,
        undo_redo_changed_no_types: bool = false,
        /// DRAFT: the diagram is safe to inline
        inlinable_diagram: bool = false,
        /// DRAFT: the compiled code is saved in a separate file
        source_only: bool = false,
        inline_if_possible: bool = false,
        transaction_failing: bool = false,
        sse_optimization_off: bool = false,
        student_only: bool = false,
        evaluation_only: bool = false,
        /// DRAFT: a polymorphic VI that adapts to the wired type
        allow_polymorphic_type_adapt: bool = false,
        /// DRAFT: inlined into static callers
        should_inline: bool = false,
        recalculate_panel_data_space: bool = false,
        /// DRAFT: a polymorphic VI, while polymorphic VIs are observed of kind LW_VI_KIND_POLYMORPHIC
        polymorphic_vi: bool = false,
        can_pass_class_to_dll: bool = false,
        undo_redo_in_progress: bool = false,
        /// DRAFT: draw the instance icon rather than the polymorphic VI's
        draw_instance_icon: bool = false,
        /// DRAFT: show the polymorphic selector when the VI is placed on a diagram
        show_polymorphic_selector: bool = false,
        /// DRAFT: clear charts and other indicators when called
        clear_indicators_on_call: bool = false,
        default_grown_view: bool = false,
        do_not_clone: bool = false,
        private_data_for_class: bool = false,
        /// DRAFT: an instance VI of an Express VI
        instance_vi: bool = false,
        default_error_handling: bool = false,
        remote_panel: bool = false,
        suppress_instance_halo: bool = false,
    };

    /// DRAFT: Bits of lw_save_record.window_flags whose name is known.
    pub const WindowFlags = packed struct(u16) {
        _0: u1 = 0,
        /// DRAFT: floating, or hidden when the LabVIEW software is not the active application;
        /// LW_VI_WINDOW_FLAG_BIT9 repeats it
        floating: bool = false,
        _2: u1 = 0,
        can_close: bool = false,
        can_resize: bool = false,
        can_minimize: bool = false,
        transparent: bool = false,
        _7: u2 = 0,
        /// DRAFT: observed set exactly when LW_VI_WINDOW_FLAG_FLOATING is
        bit9: bool = false,
        _10: u6 = 0,

        pub const role_unknown = [_]std.meta.FieldEnum(WindowFlags){.bit9};
    };

    /// DRAFT: Bits of lw_save_record.hidden_button_flags, the toolbar buttons hidden while the VI runs, whose name is
    /// known.
    pub const HiddenButtonFlags = packed struct(u16) {
        run: bool = false,
        _1: u4 = 0,
        run_continuously: bool = false,
        _6: u1 = 0,
        abort: bool = false,
        _8: u8 = 0,
    };

    /// DRAFT: Bits of lw_save_record.panel_flags whose name is known.
    pub const PanelFlags = packed struct(u16) {
        vertical_scroll_bar: bool = false,
        horizontal_scroll_bar: bool = false,
        title_bar: bool = false,
        /// DRAFT: show the toolbar while the VI runs
        toolbar: bool = false,
        /// DRAFT: show the menu bar while the VI runs
        menu_bar: bool = false,
        /// DRAFT: center the window when the VI runs
        auto_center: bool = false,
        /// DRAFT: maximize the window when the VI runs
        size_to_screen: bool = false,
        /// DRAFT: no default run-time shortcut menus on front-panel objects
        no_runtime_popup: bool = false,
        /// DRAFT: highlight the Boolean control whose shortcut key is Enter
        mark_return_button: bool = false,
        _9: u1 = 0,
        /// DRAFT: keep the window's proportions across monitor resolutions
        scale_proportionally: bool = false,
        _11: u5 = 0,
    };

    /// DRAFT: Bits of lw_save_record.state_flags whose name is known.
    pub const StateFlags = packed struct(u32) {
        _0: u9 = 0,
        /// DRAFT: breakpoints, probes, highlighting and single-stepping are allowed
        debug_capable: bool = false,
        _10: u5 = 0,
        /// DRAFT: print the front panel every time the VI completes
        print_after_execution: bool = false,
        _16: u16 = 0,
    };

    /// DRAFT: The values of lw_save_record.priority that have a name; the file may hold others.
    pub const Priority = enum(u16) {
        background = 0,
        normal = 1,
        above_normal = 2,
        high = 3,
        time_critical = 4,
        /// DRAFT: subroutine priority, set together with LW_VI_STATUS_FLAG_SUBROUTINE
        subroutine = 5,
        _,
    };

    /// DRAFT: The values of lw_save_record.kind that have a name; the file may hold others.
    pub const Kind = enum(u16) {
        dialog = 0,
        probe = 1,
        /// DRAFT: a VI with a front panel and a block diagram
        standard = 2,
        clipboard = 3,
        /// DRAFT: the VI behind a global variable
        global = 4,
        hierarchy = 5,
        /// DRAFT: a custom control or indicator
        control = 6,
        config = 7,
        proxy_caller = 8,
        proxy_callee = 9,
        /// DRAFT: a simulation subsystem
        subsystem = 10,
        /// DRAFT: a polymorphic VI. Its instances are the files of its VIVI links; its CPST section holds one
        /// menu text per instance, not the instances' names: the entry in the node's Select Type menu,
        /// where ':' nests submenus. Its CPSP section holds, per instance, the text drawn in the
        /// polymorphic VI selector
        polymorphic = 11,
        /// DRAFT: an XControl facade
        facade = 12,
        /// DRAFT: an XControl method
        method = 13,
        _,
    };

    /// DRAFT: The values of lw_save_record.execution_system that have a name; the file may hold others.
    pub const ExecutionSystem = enum(i32) {
        same_as_caller = -1,
        user_interface = 0,
        standard = 1,
        instrument_io = 2,
        data_acquisition = 3,
        other1 = 4,
        other2 = 5,
        _,
    };

    /// DRAFT: The values of lw_save_record.control_style that have a name; the file may hold others.
    pub const ControlStyle = enum(u16) {
        modern = 0,
        classic = 1,
        system = 2,
        silver = 3,
        nxg = 4,
        _,
    };

    /// DRAFT: What follows the digest at offset 96 of a save record.
    pub const TailForm = enum(u32) {
        /// DRAFT: nothing follows digest_96
        none,
        /// DRAFT: unknown_112 and unknown_116
        words,
        /// DRAFT: those words, then unknown_120
        guid,
        /// DRAFT: those, then unknown_136 as one byte
        guid_byte,
        /// DRAFT: those words and unknown_120, then unknown_136 and unknown_140
        guid_words,
        /// DRAFT: those, then digest_144
        digest,
        /// DRAFT: rest: what follows digest_96 takes none of these forms
        other,
    };
};

/// DRAFT: The revision history record.
pub const History = extern struct {
    section: Ref(.section),
    format_version: u32,
    flags: u32,
    /// DRAFT: the revision number the History window shows
    revision: u32,
    zero_12: u32,
    zero_28: u32,
    zero_32: u32,
    unknown_rect_top: i16,
    unknown_rect_left: i16,
    unknown_rect_bottom: i16,
    unknown_rect_right: i16,
    unknown_16: u32,
    unknown_36: u32,

    pub const meta: Meta(History) = .{
        .table = .history,
        .layer = .stored,
        .role_unknown = &.{ .zero_12, .zero_28, .zero_32, .unknown_rect_top, .unknown_rect_left, .unknown_rect_bottom, .unknown_rect_right, .unknown_16, .unknown_36 },
        .placed_fields = true,
    };
};

/// DRAFT: The font table that the heaps' text runs name fonts from.
pub const FontTable = extern struct {
    section: Ref(.section),
    version: u16,
    /// DRAFT: the platform that saved it; LW_TEXT_ENCODING_BASIS_PLATFORM reads it
    platform: u16,
    /// DRAFT: how many of the leading fonts are predefined
    predefined_slots: u16,
    reserved: Reserved(u16),
    fonts: Run(.font),
    /// DRAFT: what follows the names
    rest: Undecoded,

    pub const meta: Meta(FontTable) = .{
        .table = .font_table,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: One font of a font table.
///
/// File layout: the names follow the records as Pascal strings, packed in the order of the fonts that
/// have one.
pub const Font = extern struct {
    /// DRAFT: where its name lies, from the start of the body; 0 when it has none
    name_offset: u32,
    /// DRAFT: the point size; 0x8000 when unset
    size: u16,
    /// DRAFT: bits
    unknown_6: u8,
    style: u8,
    /// DRAFT: the weight; 0x8000 when unset
    weight: u16,
    /// DRAFT: the pixel size it renders at
    resolved_size: u16,
    /// DRAFT: a metric
    unknown_12: u16,
    /// DRAFT: a metric
    unknown_14: u16,
    /// DRAFT: the font's name; empty when it has none
    name: TextSpan,

    pub const meta: Meta(Font) = .{
        .table = .font,
        .layer = .stored,
        .role_unknown = &.{ .unknown_6, .unknown_12, .unknown_14 },
        .placed_fields = true,
    };
};

/// DRAFT: A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog
/// type (FPTD). The type the CONP section names is lw_summary.connector. CPC2 names a second connector type,
/// whose role beside CONP's is not established; in a polymorphic VI it is a function type where CONP
/// names the polymorphic VI type. A CPD2 section is observed to repeat the index of the CPC2 section
/// beside it.
///
/// FPTD names the type a datalog of the VI's panel would use, observed to be a datalog refnum whose record is a
/// two-member cluster, the second member being the cluster of the front panel's data items. The first
/// member's role is not known.
pub const TypeRef = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: LW_TYPE_REF_FORM_INDEX: the top-level position in the document's one VCTP pool
    index: lw.types.TopPosition,
    /// DRAFT: LW_TYPE_REF_FORM_POOL: the section's own pool; otherwise LW_NONE
    pool: Optional(Ref(.type_pool)),
    /// DRAFT: LW_TYPE_REF_FORM_PREFIXED: the bytes after the length
    rest: Undecoded,

    pub const meta: Meta(TypeRef) = .{
        .table = .type_ref,
        .layer = .stored,
        .placed_fields = true,
        .types_in = .document,
    };

    /// DRAFT: How a type reference names its type.
    pub const Form = enum(u32) {
        /// DRAFT: index: a big-endian u16 top-level position, counted from 1, in the document's one VCTP pool
        index,
        /// DRAFT: pool: the section's own type pool, whose one top-level type is the type
        pool,
        /// DRAFT: a big-endian u16 equal to the body's length, then rest
        prefixed,
    };
};

/// DRAFT: A 32 by 32 icon of palette indices, rows top to bottom.
pub const Icon = extern struct {
    section: Ref(.section),
    /// DRAFT: bits per pixel: 8, 4 or 1
    depth: u32,
    /// DRAFT: the pixels: 32 * 32 * depth / 8 bytes. At 1 bit the pixels are packed most significant bit
    /// first, 1 black and 0 white. At 8 bits each byte is an index into the classic Macintosh
    /// 256-color system palette. At 4 bits each nibble is an index into a palette that is not
    /// established
    pixels: BytesSpan,

    pub const meta: Meta(Icon) = .{
        .table = .icon,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: A data-space image. The head repeats the geometry and holds zero words; lw_emit writes those.
pub const Image = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: the width the head records
    width: u16,
    /// DRAFT: the height the head records
    height: u16,
    /// DRAFT: bits per pixel
    depth: u16,
    /// DRAFT: not LW_IMAGE_FORM_HEADER: the half-word at offset 16
    unknown_16: u16,
    /// DRAFT: the raster's size in bytes; a negative value before a PNG image
    pixel_bytes: i32,
    /// DRAFT: the PNG forms: the PNG image; otherwise LW_NONE
    picture: Optional(Ref(.picture)),
    /// DRAFT: not LW_IMAGE_FORM_HEADER: the word at offset 12, the number of bytes after it
    length_12: u32,
    /// DRAFT: not LW_IMAGE_FORM_HEADER: the word at offset 18, the number of bytes after it
    length_18: u32,
    /// DRAFT: not LW_IMAGE_FORM_HEADER: the word at offset 40
    unknown_40: u32,
    /// DRAFT: not LW_IMAGE_FORM_HEADER: the half-word at offset 44
    unknown_44: u16,
    /// DRAFT: LW_IMAGE_FORM_PADDED_PNG: the half-word at offset 46
    unknown_46: u16,
    /// DRAFT: LW_IMAGE_FORM_HEADER: the 6 bytes after the geometry
    head: Undecoded,
    /// DRAFT: LW_IMAGE_FORM_RASTER: width * height * depth / 8 bytes of pixels, whose channel order and
    /// row padding are not established
    pixels: Classed,
    /// DRAFT: what follows the PNG image or the pixels
    rest: Undecoded,

    pub const meta: Meta(Image) = .{
        .table = .image,
        .layer = .stored,
        .role_unknown = &.{ .unknown_16, .unknown_40, .unknown_44, .unknown_46 },
        .placed_fields = true,
    };

    /// DRAFT: How a data-space image is written.
    pub const Form = enum(u32) {
        /// DRAFT: the geometry alone
        header,
        /// DRAFT: the head and six more bytes, then a PNG image
        png,
        /// DRAFT: the head and eight more bytes, then a PNG image
        padded_png,
        /// DRAFT: the head and six more bytes, then pixels
        raster,
    };
};

/// DRAFT: A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored.
pub const Picture = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: the width of the image, or of an MNG frame
    width: u32,
    /// DRAFT: the height of the image, or of an MNG frame
    height: u32,
    /// DRAFT: MNG: ticks per second
    ticks_per_second: u32,
    /// DRAFT: MNG: the layer count its header states
    layer_count: u32,
    /// DRAFT: MNG: the frame count its header states
    frame_count: u32,
    /// DRAFT: MNG: the play time
    play_time: u32,
    /// DRAFT: MNG: the simplicity profile
    simplicity_profile: u32,
    /// DRAFT: PNG: the bit depth
    bit_depth: u16,
    /// DRAFT: PNG: the color type
    color_type: u16,
    /// DRAFT: PNG: the compression method
    compression: u16,
    /// DRAFT: PNG: the filter method
    filter: u16,
    /// DRAFT: PNG: the interlace method
    interlace: u16,
    reserved: Reserved(u16),
    /// DRAFT: its chunks, the end chunk last
    chunks: Run(.picture_chunk),
    /// DRAFT: what follows the end chunk
    rest: Undecoded,

    pub const meta: Meta(Picture) = .{
        .table = .picture,
        .layer = .stored,
        .placed_fields = true,
    };

    /// DRAFT: Which picture format a picture is.
    pub const Form = enum(u32) {
        png,
        mng,
    };
};

/// DRAFT: One chunk of a picture after its header.
pub const PictureChunk = extern struct {
    type: Fourcc,
    /// DRAFT: the chunk's data; the file holds its checksum
    data: BytesSpan,

    pub const meta: Meta(PictureChunk) = .{
        .table = .picture_chunk,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: Compiled code for one architecture. The regions are classed as machine code and data for the
/// architecture; the reader frames every count, offset and word around them, and does not interpret
/// them. Integers in the file are little-endian, except `architecture`, and so are those of the imports
/// and fixups. Offsets are from the start of the section.
///
/// File layout: the header is five words, unknown_0, architecture, table_at, unknown_12 and unknown_16,
/// and the characters "code". LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS are read for the
/// architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose address
/// words are 8. After the header:
/// In LW_CODE_FORM_REGIONS:
///   1. unknown_24, unknown_28, an address word of zero, and the offset of the trailer as an address word;
///   2. `fill` zero bytes, then the regions back to back, up to table_at;
///   3. the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero words
///      and each region's offset; each import as its two half-words, a count and that many fixups; then
///      each region's offset again, a count and that many fixups;
///   4. the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the trailer's
///      offset again, a count of texts, and each text as a word of its length and its bytes, padded with
///      zero bytes to a multiple of four.
/// In LW_CODE_FORM_LISTS:
///   1. unknown_24 and unknown_28 when unknown_12 has bit 0x100, an address word of zero, and the offset of
///      the trailer as an address word;
///   2. one region, up to table_at;
///   3. entries, then an address word of zero;
///   4. pages, then `fill` zero bytes up to the trailer;
///   5. the trailer: the characters "CODE", trailer_unknown_4, trailer_fill zero bytes, the trailer's offset
///      again as an address word, and, when `counted` is 1, a count of texts and the texts as in
///      LW_CODE_FORM_REGIONS.
pub const Code = extern struct {
    section: Ref(.section),
    form: Form,
    architecture: Fourcc,
    /// DRAFT: the word at offset 0; in LW_CODE_FORM_REGIONS, an offset that lies in a region
    unknown_0: u32,
    /// DRAFT: the word at offset 8: where the regions end, and where the fixup table begins in
    /// LW_CODE_FORM_REGIONS and the entries in LW_CODE_FORM_LISTS
    table_at: u32,
    unknown_12: u32,
    unknown_16: u32,
    /// DRAFT: LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
    /// offset 24
    unknown_24: u32,
    /// DRAFT: LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
    /// offset 28
    unknown_28: u32,
    /// DRAFT: LW_CODE_FORM_REGIONS: how many zero bytes lie between the header and the first region.
    /// LW_CODE_FORM_LISTS: how many lie between the pages and the trailer
    fill: u32,
    /// DRAFT: LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS: the word after "CODE"
    trailer_unknown_4: u32,
    /// DRAFT: LW_CODE_FORM_LISTS: how many zero bytes lie between trailer_unknown_4 and the trailer's
    /// offset, a multiple of four
    trailer_fill: u32,
    /// DRAFT: LW_CODE_FORM_LISTS: 1 when the trailer ends with a count of texts, 0 when it ends with the
    /// trailer's offset
    counted: u32,
    /// DRAFT: its regions, in file order
    regions: Run(.code_region),
    /// DRAFT: the imports of its fixup table, in file order
    imports: Run(.code_import),
    /// DRAFT: the trailer's texts, printable ASCII; role not known
    texts: Run(.text),
    /// DRAFT: LW_CODE_FORM_LISTS: the list at table_at, eight bytes an entry: an offset word into the
    /// region and two half-words (role not known). The entry whose offset word is 1 closes the list
    /// and is its last
    entries: BytesSpan,
    /// DRAFT: LW_CODE_FORM_LISTS: a half-word count of 64 KiB pages, then for each page a half-word count
    /// and that many half-word offsets in it; each offset is the place of an address word in the
    /// region whose value is an offset into the region
    pages: BytesSpan,
    /// DRAFT: LW_CODE_FORM_IMAGE: what follows the header
    rest: Undecoded,

    pub const meta: Meta(Code) = .{
        .table = .code,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16, .unknown_24, .unknown_28, .trailer_unknown_4, .texts, .entries },
        .placed_fields = true,
    };

    /// DRAFT: How a code section is written.
    pub const Form = enum(u32) {
        /// DRAFT: only the header is read: rest holds what follows it
        image,
        /// DRAFT: regions, a fixup table and a trailer, laid out as lw_code says
        regions,
        /// DRAFT: one region, a list of entries, a list of pages and a trailer, laid out as lw_code says
        lists,
    };
};

/// DRAFT: One region of a code section: one of the regions of form LW_CODE_FORM_REGIONS, or the one region of
/// form LW_CODE_FORM_LISTS, which lists no fixups.
pub const CodeRegion = extern struct {
    /// DRAFT: where it begins in the section
    offset: u32,
    /// DRAFT: machine code and data for the section's architecture
    bytes: Classed,
    /// DRAFT: the fixups the table lists after this region's offset. Each one's unknown_8 word, added to
    /// that offset, does not pass the fixup table
    fixups: Run(.code_fixup),

    pub const meta: Meta(CodeRegion) = .{
        .table = .code_region,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: One import of a code section's fixup table: two framed half-words and the fixups listed after
/// them.
pub const CodeImport = extern struct {
    unknown_0: u16,
    unknown_2: u16,
    fixups: Run(.code_fixup),

    pub const meta: Meta(CodeImport) = .{
        .table = .code_import,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_2 },
        .placed_fields = true,
    };
};

/// DRAFT: One fixup of an import or a region of a code section: a place in a region, and the words the table
/// gives it.
pub const CodeFixup = extern struct {
    /// DRAFT: the first half-word. In i386 sections, a fixup whose unknown_0 is 2 lies right after a byte
    /// 0xE8, the x86 call opcode
    unknown_0: u16,
    /// DRAFT: the region the place lies in: its place among the section's regions, counted from 0
    region: u16,
    /// DRAFT: where the place lies, from the start of that region
    offset: u32,
    /// DRAFT: the third word; lw_code_region.fixups bounds it
    unknown_8: u32,

    pub const meta: Meta(CodeFixup) = .{
        .table = .code_fixup,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_8 },
        .placed_fields = true,
    };
};

/// DRAFT: A store of name and value tags. A tag is a name and variant pair that VI Server's Set Tag method
/// attaches to an object and Get Tag reads back. A tag set with Is Persistent? true is saved with the
/// VI: in VITS when it belongs to the VI, in BDTS or FPTS when it belongs to an object of the block
/// diagram or the front panel. Names are free strings chosen by whoever sets them, so no closed set
/// exists.
pub const TagStore = extern struct {
    section: Ref(.section),
    form: Form,
    value_framing: ValueFraming,
    /// DRAFT: LW_TAG_STORE_FORM_DIAGRAM: an oid and a tag count per object, two words each
    objects: Run(.word),
    entries: Run(.tag_entry),
    /// DRAFT: what follows the last entry
    rest: Undecoded,

    pub const meta: Meta(TagStore) = .{
        .table = .tag_store,
        .layer = .stored,
        .placed_fields = true,
    };

    /// DRAFT: Which kind of tag store a tag store is.
    pub const Form = enum(u32) {
        /// DRAFT: entries: the VI's tags
        vi,
        /// DRAFT: the BDTS and FPTS sections. objects: an oid and a tag count per object. entries: their tags
        /// in turn
        diagram,
    };

    /// DRAFT: How a tag's value is framed. VI tag stores are observed to frame values bare in files saved by
    /// LabVIEW 8 through 14, with a length from LabVIEW 15, and with a length that counts itself in LabVIEW 7.
    pub const ValueFraming = enum(u32) {
        /// DRAFT: the flattened variant alone
        bare,
        /// DRAFT: a big-endian u32 length, then the flattened variant
        length,
        /// DRAFT: a big-endian u32 length that counts its own four bytes, then the value
        self_length,
    };
};

/// DRAFT: One name and value tag: a name and a flattened variant.
pub const TagEntry = extern struct {
    name: TextSpan,
    /// DRAFT: the value, when the reader frames it; otherwise LW_NONE
    variant: Optional(Ref(.variant)),
    /// DRAFT: the value, framed as its store says, when the reader does not frame it
    value: Undecoded,

    pub const meta: Meta(TagEntry) = .{
        .table = .tag_entry,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: A flattened variant: the version word of the LabVIEW version that flattened it, its own types, the
/// value of its top-level type flattened by that type, and its attributes, each a u32-counted name and a
/// variant.
pub const Variant = extern struct {
    section: Ref(.section),
    version: VersionWord,
    /// DRAFT: its types and top-level list: a pool of grammar LW_TYPE_GRAMMAR_VARIANT
    pool: Ref(.type_pool),
    /// DRAFT: an attribute's name; empty for a variant that is not an attribute
    name: TextSpan,
    /// DRAFT: the value of the one top-level type, flattened by it; empty when the list is empty
    data: BytesSpan,
    /// DRAFT: when the top-level type's code is 0x30, a string, and one of its bytes is below 0x20 other
    /// than tab, line feed and carriage return: the string's bytes after its length word, which
    /// `data` then holds alone, unless an icon edit frames them; empty otherwise
    classed: Classed,
    /// DRAFT: the icon edit that frames the string's bytes after its length word, for a value of the tag
    /// NI_IconEditor that the reader frames; otherwise LW_NONE
    icon_edit: Optional(Ref(.icon_edit)),
    /// DRAFT: its attributes, none of which has attributes of its own
    attributes: Run(.variant),

    pub const meta: Meta(Variant) = .{
        .table = .variant,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: The icon editor's document, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant
/// after its length word, in the one form the reader frames.
///
/// File layout: the version text, a carriage return and a zero byte, then a flattened object of one
/// class level:
///   1. the u32 1, the count of levels;
///   2. the qualified name of its class: a byte that counts the bytes after it to the end of the name,
///      each part as a Pascal string, and a zero byte; then zero bytes up to a multiple of four from the
///      count;
///   3. the class version as four u16;
///   4. the u32 length of the object's data;
///   5. that data: data_unknown_0 and data_unknown_2 as u16; a path (the characters "PTH0", the u32 length
///      of what follows, the u16 path type, a u16 count and the components as Pascal strings); the
///      composite picture, u32-counted; a u32 count of layers and the layers, each a flattened object of
///      the same shape whose data lw_icon_layer describes; four u32-counted texts; four u32 words; the
///      font name, u32-counted; five bytes.
pub const IconEdit = extern struct {
    /// DRAFT: the version, in ASCII, before the carriage return
    version: TextSpan,
    /// DRAFT: the parts of the qualified name of its class
    class_name_parts: Run(.text),
    class_major: u16,
    class_minor: u16,
    class_fix: u16,
    class_build: u16,
    data_unknown_0: u16,
    data_unknown_2: u16,
    path_type: u32,
    path_components: Run(.text),
    /// DRAFT: the picture after the path, as picture drawing instructions
    composite: Classed,
    /// DRAFT: its layers, in file order
    layers: Run(.icon_layer),
    /// DRAFT: the four texts after the layers; role not known
    texts: Run(.text),
    /// DRAFT: the four words after the texts; role not known
    words: Run(.word),
    font: TextSpan,
    /// DRAFT: the five bytes after the font name, one per row; role not known
    end_bytes: Run(.word),

    pub const meta: Meta(IconEdit) = .{
        .table = .icon_edit,
        .layer = .stored,
        .role_unknown = &.{ .data_unknown_0, .data_unknown_2, .texts, .words, .end_bytes },
    };
};

/// DRAFT: One layer of an icon edit.
///
/// File layout: the layer's data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its name,
/// u32-counted, then end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form
/// LW_ICON_PICTURE_FORM_PIXMAP or LW_ICON_PICTURE_FORM_MASKED is one drawing instruction: the u16 opcode,
/// the u32 length of what follows, the u32 length of the pixels, rect_top, rect_left, rect_bottom and
/// rect_right as i16, depth as u16, picture_unknown_20 and picture_unknown_24 as u32, picture_unknown_28
/// as u16, the pixels and, for opcode 0x28, the mask.
pub const IconLayer = extern struct {
    /// DRAFT: the parts of the qualified name of its class
    class_name_parts: Run(.text),
    class_major: u16,
    class_minor: u16,
    class_fix: u16,
    class_build: u16,
    unknown_0: i32,
    unknown_4: i32,
    name: TextSpan,
    end_unknown_0: u8,
    end_unknown_1: u8,
    end_unknown_2: u16,
    picture_form: PictureForm,
    /// DRAFT: the top of the rectangle the pixels fill
    rect_top: i16,
    /// DRAFT: the left of the rectangle the pixels fill
    rect_left: i16,
    /// DRAFT: the bottom of the rectangle the pixels fill
    rect_bottom: i16,
    /// DRAFT: the right of the rectangle the pixels fill
    rect_right: i16,
    /// DRAFT: bits per pixel
    depth: u16,
    picture_unknown_28: u16,
    picture_unknown_20: u32,
    picture_unknown_24: u32,
    /// DRAFT: the pixels, whose row layout is not established
    pixels: Classed,
    /// DRAFT: LW_ICON_PICTURE_FORM_MASKED: what follows the pixels
    mask: Classed,
    /// DRAFT: LW_ICON_PICTURE_FORM_OTHER: the whole picture
    picture: Classed,

    pub const meta: Meta(IconLayer) = .{
        .table = .icon_layer,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_4, .end_unknown_0, .end_unknown_1, .end_unknown_2, .picture_unknown_28, .picture_unknown_20, .picture_unknown_24 },
        .placed_fields = true,
    };

    /// DRAFT: How an icon layer's picture is read.
    pub const PictureForm = enum(u32) {
        /// DRAFT: picture: the whole picture, not read
        other,
        /// DRAFT: one drawing instruction of opcode 0x1d: the pixel head and the pixels
        pixmap,
        /// DRAFT: one drawing instruction of opcode 0x28: the pixel head, the pixels and a mask
        masked,
    };
};

/// DRAFT: Print settings. Integers and floats in the file are little-endian, except unknown_40 and unknown_44.
/// The printable area in points over 72, plus the margins, is the paper's size in inches.
///
/// File layout: 28 zero bytes follow unknown_44, and 8 follow unknown_116.
pub const Print = extern struct {
    section: Ref(.section),
    zero_0: u32,
    /// DRAFT: a word: 1 or 0x01000000
    unknown_4: u32,
    zero_16: u32,
    zero_24: u32,
    /// DRAFT: how many pixels make a point
    pixels_per_point: FloatBits,
    /// DRAFT: the top margin in inches
    margin_top: FloatBits,
    /// DRAFT: the left margin in inches
    margin_left: FloatBits,
    /// DRAFT: the bottom margin in inches
    margin_bottom: FloatBits,
    /// DRAFT: the right margin in inches
    margin_right: FloatBits,
    /// DRAFT: a float: one half
    unknown_116: FloatBits,
    printable_height_pixels: u16,
    printable_width_pixels: u16,
    printable_height_points: u16,
    printable_width_points: u16,
    printable_height_points_again: u16,
    printable_width_points_again: u16,
    unknown_8: u32,
    unknown_12: u32,
    unknown_36: u32,
    unknown_40: u32,
    unknown_44: u32,
    unknown_76: u32,
    unknown_80: u32,
    unknown_84: u32,
    unknown_88: u32,
    unknown_108: u32,
    /// DRAFT: the big-endian u32 words after the record
    extra_words: Run(.word),

    pub const meta: Meta(Print) = .{
        .table = .print,
        .layer = .stored,
        .role_unknown = &.{ .zero_0, .unknown_4, .zero_16, .zero_24, .unknown_116, .unknown_8, .unknown_12, .unknown_36, .unknown_40, .unknown_44, .unknown_76, .unknown_80, .unknown_84, .unknown_88, .unknown_108 },
        .placed_fields = true,
    };
};

/// DRAFT: A Windows enhanced metafile. Integers in the file are little-endian.
pub const Metafile = extern struct {
    section: Ref(.section),
    /// DRAFT: the left of the bounds, in device units
    bounds_left: i32,
    /// DRAFT: the top of the bounds, in device units
    bounds_top: i32,
    /// DRAFT: the right of the bounds, in device units
    bounds_right: i32,
    /// DRAFT: the bottom of the bounds, in device units
    bounds_bottom: i32,
    /// DRAFT: the left of the frame, in hundredths of a millimeter
    frame_left: i32,
    /// DRAFT: the top of the frame, in hundredths of a millimeter
    frame_top: i32,
    /// DRAFT: the right of the frame, in hundredths of a millimeter
    frame_right: i32,
    /// DRAFT: the bottom of the frame, in hundredths of a millimeter
    frame_bottom: i32,
    version: u32,
    /// DRAFT: the size the header states
    file_bytes: u32,
    header_record_count: u32,
    handle_count: u16,
    reserved: Reserved(u16),
    description_length: u32,
    description_offset: u32,
    palette_entries: u32,
    device_width: u32,
    device_height: u32,
    device_width_mm: u32,
    device_height_mm: u32,
    header_rest: Undecoded,
    /// DRAFT: its records, the end record last
    records: Run(.metafile_record),
    /// DRAFT: what follows the end record
    rest: Undecoded,

    pub const meta: Meta(Metafile) = .{
        .table = .metafile,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: One record of a metafile after its header. Records of the types below are read into words and
/// classed spans, when their sizes agree; other records keep their parameters in rest.
///
/// File layout, by record type of the open specification [MS-EMF]; every word is little-endian:
///   - 76 (EMR_BITBLT) and 81 (EMR_STRETCHDIBITS), when their offsets place the bitmap right after their
///     fixed fields: those fields (23 or 18 words, in the specification's order), the bitmap's header and
///     color table (bitmap_info), and its pixels (bits).
///   - 70 (EMR_COMMENT), whose data is a public comment holding a Windows metafile (identifier GDIC,
///     comment type 0x80000001): seven words (the data size, the identifier, the comment type, three words
///     not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes that pad the
///     record (rest).
///   - 9, 10 and 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX): two words.
///   - 17 to 20, 24, 25, 37 and 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2,
///     EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE): one word.
///   - 38 (EMR_CREATEPEN): five words.
///   - 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high
///     halves of one word, and each entry.
///   - 14 (EMR_EOF): the entry count, the offset 16, each palette entry and the record's size.
///   - 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the region, a 32-byte header and its
///     rectangles.
pub const MetafileRecord = extern struct {
    type: u32,
    /// DRAFT: the part of the record's parameters that is not read
    rest: Undecoded,
    /// DRAFT: the fixed fields of a bitmap record or a public comment record, or all of a record read as
    /// words
    words: Run(.word),
    /// DRAFT: a bitmap record's DIB header and color table, which its words place; empty when it has none
    bitmap_info: Classed,
    /// DRAFT: a bitmap record's DIB pixels, which its words place; empty when it has none
    bits: Classed,
    /// DRAFT: the Windows metafile that a public comment record's words place; empty when it has none
    windows_metafile: Classed,

    pub const meta: Meta(MetafileRecord) = .{
        .table = .metafile_record,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: A text record (a TRec section): one piece of text on the panel or diagram of a file saved before
/// LabVIEW 8.6, which a label names by the section's id (attribute 0x12d): the text's bounds, a
/// background color and the text itself.
pub const TextRecord = extern struct {
    section: Ref(.section),
    unknown_8: u32,
    /// DRAFT: the background color as 0x00RRGGBB, 0x01000000 meaning transparent
    background: u32,
    zero_36: u32,
    rect_top: i16,
    rect_left: i16,
    rect_bottom: i16,
    rect_right: i16,
    unknown_0: u32,
    unknown_4: u32,
    unknown_20: u32,
    unknown_24: u32,
    unknown_28: u32,
    unknown_32: u32,
    unknown_44: u32,
    unknown_48: u32,
    unknown_52: u32,
    unknown_56: u32,
    unknown_60: u32,
    unknown_64: u32,
    unknown_68: u32,
    /// DRAFT: its runs, each a u32 length and the text
    runs: Run(.text),

    pub const meta: Meta(TextRecord) = .{
        .table = .text_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_8, .zero_36, .unknown_0, .unknown_4, .unknown_20, .unknown_24, .unknown_28, .unknown_32, .unknown_44, .unknown_48, .unknown_52, .unknown_56, .unknown_60, .unknown_64, .unknown_68 },
        .placed_fields = true,
    };
};

/// DRAFT: A LabVIEW library's directory, an ADir section.
///
/// File layout: big-endian u32 words, the second the characters adir, then a big-endian u32 count and
/// that many entries.
pub const Directory = extern struct {
    section: Ref(.section),
    unknown_0: u32,
    /// DRAFT: the word after adir: the directory's format
    version: u32,
    unknown_12: u32,
    unknown_16: u32,
    entries: Run(.directory_entry),

    pub const meta: Meta(Directory) = .{
        .table = .directory,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16 },
        .placed_fields = true,
    };
};

/// DRAFT: One entry of a directory: one member of the LabVIEW library.
///
/// File layout: eight big-endian u32 words and a Pascal string, then zero bytes up to a multiple of four
/// bytes from the start of the section.
pub const DirectoryEntry = extern struct {
    /// DRAFT: the id of the UCRF section that holds the member; the member is the row lw_find(doc,
    /// LW_T_SECTION, ((uint64_t)0x55435246 << 32) | id) gives, 0x55435246 being UCRF
    id: u32,
    /// DRAFT: the member's kind, as lw_file.kind gives it for a member that is a file
    kind: Fourcc,
    /// DRAFT: the member's lw_save_record.version, where the member has one
    version: VersionWord,
    unknown_12: u32,
    unknown_16: u32,
    unknown_20: u32,
    unknown_24: u32,
    unknown_28: u32,
    /// DRAFT: the member's name, as its UCRF section is named
    name: TextSpan,

    pub const meta: Meta(DirectoryEntry) = .{
        .table = .directory_entry,
        .layer = .stored,
        .role_unknown = &.{ .unknown_12, .unknown_16, .unknown_20, .unknown_24, .unknown_28 },
        .placed_fields = true,
    };
};
