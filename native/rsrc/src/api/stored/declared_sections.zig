const lw = @import("../../labwright_rsrc.zig");
const schema = @import("../../schema.zig");
const Ref = lw.Ref;
const Run = lw.Run;
const Meta = schema.Meta;
const Undecoded = lw.Span.Undecoded;

/// DRAFT: A heap in the c encoding: a BDHc or FPHc section. Its records are read by the rules of lw_record,
/// except that an object or reference holds no oid (LW_RECORD_FLAG_BARE_OID, LW_RECORD_FLAG_VOID_OID).
///
/// File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
/// big-endian u16 values, and a big-endian u32 that gives the table's length in bytes.
pub const CHeap = extern struct {
    section: Ref(.section),
    /// DRAFT: the records of the stream
    records: Run(.record),
    /// DRAFT: what follows the last record of the stream the reader could frame
    rest: Undecoded,
    /// DRAFT: the values of the table, in order
    values: Run(.word),

    pub const meta: Meta(CHeap) = .{
        .table = .c_heap,
        .layer = .stored,
        .placed_fields = true,
    };
};
