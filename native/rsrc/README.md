# labwright_rsrc

A native library that reads, writes and edits LabVIEW RSRC files (VIs, controls, libraries, menus,
and the PNG snippets that carry a VI). Its whole interface is the C header
`include/labwright_rsrc.h`: a parsed file is an immutable document of typed tables, `lw_emit` writes
the file back from the stored tables alone, and an edit makes a new document by replacing whole
tables while sharing the rest.

For every file `lw_parse` accepts, `lw_emit(doc, LW_EMIT_INFLATED)` equals the input with every
compressed section replaced by its inflated body. Where a file departs from a rule the writer
applies, the departure is a row of `LW_T_DEVIATION`; `lw_rows(NULL, LW_T_RULE, &n)` lists the rules.

Tables filled today: the container (`LW_T_FILE`, `LW_T_SECTION`, `LW_T_OPAQUE`, `LW_T_DEVIATION`),
the heaps (`LW_T_HEAP`, `LW_T_RECORD`, `LW_T_ITEM`), types and data (`LW_T_TYPE_POOL`, `LW_T_TYPE`,
`LW_T_TYPE_MAP`, `LW_T_TYPE_MAP_ENTRY`, `LW_T_HEAP_TYPES`, `LW_T_DATA_SPACE`, `LW_T_DATA_SLOT`), link
info (`LW_T_LINK_LIST`, `LW_T_LINK`, `LW_T_LINK_PART`), `LW_T_WORD`, `LW_T_TEXT`, `LW_T_FAULT`, and
the catalogues `LW_T_TAG`, `LW_T_TYPE_CODE`, `LW_T_LINK_KIND` and `LW_T_RULE`. `BDHb` and `FPHb`
are heaps; `VCTP`, `TM80`, `DTHP`, `DFDS`, `LIvi`, `LIbd`, `LIfp` and `LIds` are typed rows, kept only
when the rows write the body back byte for byte; a section whose body is a whole RSRC image is a
nested document read with `lw_open`; every other section is opaque.

Compression uses libdeflate alone. Stock zlib 1.3 at level 6 reproduces every stored stream of the
corpus byte for byte, and this library deliberately does not try to.

## Layout

| Path | What |
|---|---|
| `include/labwright_rsrc.h` | the API and every row type |
| `schema/labwright_rsrc_schema.c` | `lw_describe`, `lw_table_count`, `lw_abi`: every table and field, in plain C11 |
| `zig/` | the implementation in Zig, with its unit tests |
| `conformance/` | a C11 suite that holds any implementation of the header to the round trip |

## Build and test

Needs Zig 0.17.1 and the libdeflate development package.

```sh
cd zig
zig build -Doptimize=ReleaseFast   # zig-out/lib: liblabwright_rsrc.a and liblabwright_rsrc.so
zig build test
```

`-Dverify-decode` (on by default, always on in the tests) re-encodes each decoded section at parse
and keeps it opaque unless its rows write its body back byte for byte; `-Dverify-decode=false`
leaves that check to the decoders.

The conformance suite builds against the Zig library and walks a directory of files:

```sh
conformance/run.sh CORPUS_DIR               # every check, then a summary; non-zero exit on any failure
conformance/run.sh --dump FILE              # every table of one file as stable text
conformance/run.sh --parse-only CORPUS_DIR  # parse alone, timed
VERIFY_DECODE=false conformance/run.sh CORPUS_DIR  # the same against a library built without the check
```

For each accepted file it checks that the inflated emission equals its own reference inflation of
the input, that parsing that emission emits it again, that the stored emission parses back to the
same inflated bytes, that an identity edit commits and emits the same bytes, and the same of every
nested document. Directories named `.git` are skipped.
