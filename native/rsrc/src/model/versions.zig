//! DRAFT: The settings of a VI or control, and the LabVIEW versions a file records. Every type is laid out
//! for C.

/// DRAFT: A LabVIEW version, as LabVIEW numbers its builds.
pub const Version = extern struct {
    major: u8,
    minor: u8,
    patch: u8,
    stage: Stage,
    build: u16,

    pub const Stage = enum(u8) { development = 2, alpha = 4, beta = 6, release = 8, _ };

    /// DRAFT: Whether `v` is `major.minor` or later.
    pub fn atLeast(v: Version, major: u8, minor: u8) bool {
        return v.major > major or (v.major == major and v.minor >= minor);
    }
};

/// DRAFT: A version a file records beside the one that saved it.
pub const Stamp = extern struct {
    id: i32,
    version: Version,
    // TODO: one file holds a text here, "Oldest compatible LabVIEW."; what LabVIEW writes in it is not known.
    /// DRAFT: empty in nearly every file
    note: @import("slice.zig").Slice(u8),
};

/// DRAFT: What a file was saved as: the version of LabVIEW that saved it, and whether LabVIEW 10.0 or later wrote it,
/// as it writes every file of 10.0 or later and those it saves for an earlier version.
pub const Saved = struct {
    version: ?Version = null,
    by_10_or_later: bool = false,
};

/// DRAFT: The language of the LabVIEW that saved a file.
pub const Region = enum(u16) { us = 0, french = 1, japanese = 14, korean = 23, chinese = 33, _ };

/// DRAFT: The code page of a document's texts: that of the machine that saved it, which the file does not
/// record.
pub const CodePage = enum(u32) { windows_1252, shift_jis, gbk, euc_kr, big5, utf_8 };

/// DRAFT: The settings of a VI or control, which VI Properties shows, and the bits LabVIEW keeps beside them.
pub const Settings = extern struct {
    /// DRAFT: the version of LabVIEW whose layout the settings follow
    version: Version,
    status: Status,
    options: Options,
    // TODO: not decoded; 4 in most files, else 0 or 0xe.
    unknown_12: u32,
    // TODO: not decoded; 3 in most files, else 1.
    unknown_16: u16,
    window: Window,
    hidden_buttons: HiddenButtons,
    panel: Panel,
    state: State,
    // TODO: not decoded; 1 in most files, else 0, 2, 4 or 5.
    unknown_28: u32,
    priority: Priority,
    kind: Kind,
    execution_system: ExecutionSystem,
    // TODO: not decoded; zero or four printable characters, which the file stores twice.
    unknown_40: u32,
    // TODO: not decoded.
    unknown_48: u32,
    // TODO: not decoded; a GUID or zero bytes.
    unknown_52: [16]u8,
    /// DRAFT: the front panel's grid in pixels
    panel_grid: u32,
    /// DRAFT: the block diagram's grid in pixels
    diagram_grid: u32,
    control_style: ControlStyle,
    // TODO: not decoded; a GUID or zero bytes.
    unknown_80: [16]u8,
    // TODO: not decoded; the MD5 digest of no bytes in every file that holds it.
    digest_96: [16]u8,
    // TODO: not decoded.
    unknown_112: u32,
    // TODO: not decoded.
    unknown_116: u32,
    // TODO: not decoded; a GUID or zero bytes.
    unknown_120: [16]u8,
    // TODO: not decoded.
    unknown_136: u32,
    // TODO: not decoded.
    unknown_140: u32,
    // TODO: not decoded; a digest.
    digest_144: [16]u8,
    // TODO: how many bytes of the settings a file stores follows neither the version that saved it nor the
    // values; the members past it hold zero.
    stored_len: u32,

    /// DRAFT: Settings of the VI, the broken state recorded when it was saved, and the edition that saved it.
    pub const Status = packed struct(u32) {
        bad_signal: bool,
        bad_node: bool,
        bad_sub_vi_link: bool,
        bad_sub_vi: bool,
        not_reservable: bool,
        reentrant: bool,
        close_after_call: bool,
        pooled_reentrancy: bool,
        load_panel: bool,
        no_diagram: bool,
        show_panel_on_load: bool,
        dynamic_dispatch: bool,
        breakpoint_set: bool,
        library_protected: bool,
        run_on_open: bool,
        show_panel_on_call: bool,
        bad_compile: bool,
        subroutine: bool,
        record_data_space: bool,
        compiler_bug: bool,
        typedef: bool,
        strict_typedef: bool,
        bad_data_display_object: bool,
        control_edit_changed: bool,
        save_parallel: bool,
        library_issues_no_run: bool,
        allow_auto_preallocation: bool,
        evaluation: bool,
        student: bool,
        has_insane_items: bool,
        property_type_issues: bool,
        broken_polymorphic_vi: bool,
    };

    pub const Options = packed struct(u32) {
        tagged_and_not_edited: bool,
        hide_instance_vi_caption: bool,
        system_vi: bool,
        visible_vi: bool,
        debug_window_vi: bool,
        template_mask: bool,
        suppress_transaction: bool,
        always_calls_parent: bool,
        undo_redo_changed_no_types: bool,
        inlinable_diagram: bool,
        source_only: bool,
        inline_if_possible: bool,
        transaction_failing: bool,
        sse_optimization_off: bool,
        student_only: bool,
        evaluation_only: bool,
        allow_polymorphic_type_adapt: bool,
        should_inline: bool,
        recalculate_panel_data_space: bool,
        polymorphic_vi: bool,
        can_pass_class_to_dll: bool,
        undo_redo_in_progress: bool,
        draw_instance_icon: bool,
        show_polymorphic_selector: bool,
        clear_indicators_on_call: bool,
        default_grown_view: bool,
        do_not_clone: bool,
        private_data_for_class: bool,
        instance_vi: bool,
        default_error_handling: bool,
        remote_panel: bool,
        suppress_instance_halo: bool,
    };

    // TODO: the bits named bit_N are not decoded.
    pub const Window = packed struct(u16) {
        bit_0: bool,
        floating: bool,
        bit_2: bool,
        can_close: bool,
        can_resize: bool,
        can_minimize: bool,
        transparent: bool,
        bit_7: bool,
        bit_8: bool,
        bit_9: bool,
        bit_10: bool,
        bit_11: bool,
        bit_12: bool,
        bit_13: bool,
        bit_14: bool,
        bit_15: bool,
    };

    // TODO: the bits named bit_N are not decoded.
    /// DRAFT: The toolbar buttons hidden while the VI runs.
    pub const HiddenButtons = packed struct(u16) {
        run: bool,
        bit_1: bool,
        bit_2: bool,
        bit_3: bool,
        bit_4: bool,
        run_continuously: bool,
        bit_6: bool,
        abort: bool,
        bit_8: bool,
        bit_9: bool,
        bit_10: bool,
        bit_11: bool,
        bit_12: bool,
        bit_13: bool,
        bit_14: bool,
        bit_15: bool,
    };

    // TODO: the bits named bit_N are not decoded.
    pub const Panel = packed struct(u16) {
        vertical_scroll_bar: bool,
        horizontal_scroll_bar: bool,
        title_bar: bool,
        toolbar: bool,
        menu_bar: bool,
        auto_center: bool,
        size_to_screen: bool,
        no_runtime_popup: bool,
        mark_return_button: bool,
        bit_9: bool,
        scale_proportionally: bool,
        bit_11: bool,
        bit_12: bool,
        bit_13: bool,
        bit_14: bool,
        bit_15: bool,
    };

    // TODO: the bits named bit_N are not decoded.
    pub const State = packed struct(u32) {
        bit_0: bool,
        bit_1: bool,
        bit_2: bool,
        bit_3: bool,
        bit_4: bool,
        bit_5: bool,
        bit_6: bool,
        bit_7: bool,
        bit_8: bool,
        debug_capable: bool,
        bit_10: bool,
        bit_11: bool,
        bit_12: bool,
        bit_13: bool,
        bit_14: bool,
        print_after_execution: bool,
        bit_16: bool,
        bit_17: bool,
        bit_18: bool,
        bit_19: bool,
        bit_20: bool,
        bit_21: bool,
        bit_22: bool,
        bit_23: bool,
        bit_24: bool,
        bit_25: bool,
        bit_26: bool,
        bit_27: bool,
        bit_28: bool,
        bit_29: bool,
        bit_30: bool,
        bit_31: bool,
    };

    pub const Priority = enum(u16) { background, normal, above_normal, high, time_critical, subroutine, _ };

    pub const Kind = enum(u16) {
        dialog,
        probe,
        standard,
        clipboard,
        global,
        hierarchy,
        control,
        config,
        proxy_caller,
        proxy_callee,
        subsystem,
        polymorphic,
        facade,
        method,
        _,
    };

    pub const ExecutionSystem = enum(i32) {
        same_as_caller = -1,
        user_interface,
        standard,
        instrument_io,
        data_acquisition,
        other1,
        other2,
        _,
    };

    pub const ControlStyle = enum(u16) { modern, classic, system, silver, nxg, _ };
};
