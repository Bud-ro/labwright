# labwright_rsrc in SPARK

A second implementation of `../include/labwright_rsrc.h`, beside `../zig`. Reading the container,
finding the image inside a PNG snippet, framing heaps, decoding types, validating edits and
writing are SPARK (`src`); a C shell (`c/lw_shell.c`) owns every allocation, calls libdeflate
(inflate, deflate, CRC-32), keeps nested documents and exports the functions of the header;
`c/lw_catalogue.c` serves the catalogues it fills and the catalogue pool their texts point into. The schema
(`../schema/labwright_rsrc_schema.c`) is compiled in as it is, so `lw_describe`, `lw_abi` and
every table of the header are the Zig library's.

## What it covers

Filled: the stored tables `LW_T_FILE`, `LW_T_SECTION`, `LW_T_OPAQUE`, `LW_T_DEVIATION`,
`LW_T_HEAP`, `LW_T_RECORD`, `LW_T_ITEM`, the typed rows of `VCTP`, `TM80` and `DTHP`
(`LW_T_TYPE_POOL`, `LW_T_TYPE`, `LW_T_WORD`, `LW_T_TEXT`, `LW_T_TYPE_MAP`,
`LW_T_TYPE_MAP_ENTRY`, `LW_T_HEAP_TYPES`); the link lists (`LW_T_LINK_LIST`, `LW_T_LINK`,
`LW_T_LINK_PART`); the declared sections, from `LW_T_TEXT_BLOCK` to `LW_T_TEXT_RECORD`, each
layout stated once as data in `Lw.Declared_Layouts` and read and written by one reader and one
writer; the derived tables `LW_T_FAULT` and `LW_T_EXTENT`
(for the rows it emits); the catalogues `LW_T_RULE` and `LW_T_ENUM`. Rules and fault reasons are
numbered as the Zig library numbers them. A section whose body is a whole RSRC image is a nested
document read with `lw_open`. Edits are validated and refused as the Zig library refuses them,
`record_form` included.

Not filled, as the header allows: every other section is opaque (`DFDS`, and a `VITS` or `BDTS`
whose values are bare flattened variants, which a `declared_undecoded` fault names), every other
derived table is empty, and every other catalogue is empty. Extents are rows only, not fields.

## Build and test

Needs the toolchain `alire.toml` pins (`gnat_native` 16.1.0, `gprbuild` 26.0.1, `gnatprove`
16.1.0) and the libdeflate development package. Put the toolchain's `bin` directories on `PATH`,
or run each command through `alr exec --` in this directory.

```sh
./build.sh                                     # lib/liblabwright_rsrc.a and .so; LW_MODE=checked keeps every run-time check
tests/run.sh                                   # the layout test (Ada) and the API test (C)
../conformance/run_spark.sh CORPUS_DIR          # the conformance suite against this library
./compare_dumps.sh CORPUS_DIR                   # every file's dump against the Zig library's, on the tables both fill
```

`compare_dumps.sh` builds the Zig library from `ZIG_ROOT` (default: this tree) with `ZIG`
(default: `zig`), and compares whole the tables this library fills whole, the type tables on the
rows it fills, sections with the bodies left to other tables masked, deviations of the container
and type rules, extents of the compared tables and faults of the reasons it reports.

## Prove

```sh
./check_bans.sh               # no assumption, exemption, suppression, address or weakened switch
./check_bans.sh --self-test
./prove.sh                    # gnatprove --level=2, every check an error unless proved
```

`spark.adc` puts every unit under `SPARK_Mode (On)`. The full proof takes about 40 minutes on 16
cores; `prove.sh` keeps its results in `obj/release/gnatprove` and proves again only what changed.
CI runs it in its own workflow, `.github/workflows/spark-proof.yml`, when a file under
`native/rsrc/spark/` or `native/rsrc/include/` changes, and on manual dispatch.

## What is proved

- Every unit is free of run-time errors (index, range, overflow, division, predicate), and every
  subprogram terminates. The release build compiles without run-time checks on the strength of
  this.
- The heap stream, `Lw.Heap_Stream.Heap_Encodes`: the bytes of a heap body are its length word
  (or the deviation that holds it), the records of a run in order with the closes of their scopes,
  then the tail. The framer (`Lw.Heap_Frame.Frame`) returns rows that `Heap_Encodes` the body it
  read. The writer (`Lw.Heap_Write.Write_Body`) writes only bytes that `Heap_Encodes` its rows, and
  returns them for every row set `Lw.Heap_Complete.Writable` admits, given the room. Two bodies
  that `Heap_Encodes` the same rows are the same bytes (`Lw.Heap_Determined.Heap_Determined`).
- The container, `Lw.Container_Spec.Container_Encodes`: the header, the data area, the info head,
  the block list, the descriptors, the names and the trailer of an image as the rows lay them out.
  The writer (`Lw.Emit`) is proved by construction to write an image that `Container_Encodes` its
  rows, with heap bodies that `Heap_Encodes` theirs and opaque bodies equal to their bytes
  (`Lw.Document_Spec.Bodies_Encode`). Two images that `Container_Encodes` the same rows are the
  same bytes (`Lw.Container_Determined`).
- The round trip, `Lw.Document_Round_Trip.Round_Trip`: an image written from the rows read from
  an image is that image, given that the read image `Container_Encodes` the rows read, that the
  section layout is kept, that the written deviations and pool extend the read ones, that the
  bodies of the read image encode the rows, and that every typed section's written body equals
  its read body.

Not proved, and so the hypotheses that remain:

- The reader (`Lw.Container_Read.Read`) establishes `Container_Encodes` by evaluating it on the
  image (`Lw.Container_Layout.Image_Holds`) and refusing the file when it does not hold.
- A typed section is kept typed only when its rows re-encode to its body byte for byte, which is
  compared at run time (`Lw.Typed`); otherwise it is opaque with a `reencode_differs` fault.
- The C shell: allocation and sizing, the arrays and counts it passes across the boundary, the
  sequence of calls, nested documents, and libdeflate's inflation, deflation and CRC-32.
- That the framer reads an accepted edit back as its own rows is not stated: `Heap_Determined`
  fixes the bytes from the rows, not the rows from the bytes. The edit validator refuses at run
  time the records the framer would read back as other records, as the Zig library does.
