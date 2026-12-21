//! Writing

/// How lw_emit writes compressed sections.
pub const EmitForm = enum(i32) {
    /// compressed sections are compressed again; the bytes may differ from those parsed
    stored,
    /// compressed sections, at every depth of nesting, are written inflated; the round trip and
    /// LW_T_EXTENT are stated in this form
    inflated,
    _,
};
