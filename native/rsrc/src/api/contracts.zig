//! DRAFT: Contracts
//!
//! These rules hold for every function below; a function's comment adds only what is its own.
//!
//! Out-parameters. On success a function writes every out-parameter it was given. On failure it sets
//! an out-parameter that receives a document or an edit to null, and leaves the others unchanged
//! unless its comment says otherwise.
//!
//! Null pointers. A null pointer where a function needs one is LW_STATUS_BAD_ARGUMENT. A function that
//! returns no status says what it returns instead. lw_retain, lw_release and lw_edit_abort do nothing
//! with a null pointer.
//!
//! Ownership. lw_parse and lw_edit_commit give a new document that holds one reference, which belongs
//! to the caller. lw_retain adds a reference and lw_release drops one. The last lw_release frees the
//! document. Every pointer obtained from a document (its rows, its pool, an inner document from
//! lw_open) stays valid until the document is freed. Catalog rows and the catalog pool are static: they
//! stay valid for the life of the process.
//!
//! Threading. Every function may be called from any thread. lw_retain and lw_release are atomic. Any
//! number of threads may read one document at the same time, including first calls that build a
//! derived table: one thread builds it and the others wait for it. A thread must not drop the last
//! reference to a document while another thread still uses the document. An lw_edit must be used by
//! one thread at a time.
//!
//! Memory. lw_parse, lw_emit and the edit functions return LW_STATUS_OUT_OF_MEMORY when memory runs
//! out. lw_rows, lw_find and lw_pool return no status. When building a derived table fails for them,
//! because memory runs out, a table or pool would pass 4 GiB, or the stored tables do not describe a file, they end the process with a message on standard error.
//! They never return a partial or empty table in place of a table they could not build.
//!
//! Cost. lw_parse reads every stored table. A derived table is built by the first call that needs it
//! and kept for the life of the document; lw_rows says which tables are built together. lw_find scans
//! the table row by row.
