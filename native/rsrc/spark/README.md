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
./prove.sh                    # every check an error unless proved
./proof_margin.sh             # after prove.sh: no check needs more than half of its prover's step limit
```

`spark.adc` puts every unit under `SPARK_Mode (On)`. Every prover is bounded by a step limit and
none by time, so the same sources give the same result on any machine at any load. `prove.sh`
runs gnatprove twice over the same proof session:

1. CVC5 and Z3, side by side on every goal, each within 30,000 steps (`--proof=per_check:all`, so
   every goal is attempted).
2. Alt-Ergo within 100,000 steps on the goals the first pass left; this pass reports and fails on
   any check still unproved.

Alt-Ergo runs alone on the remainder because its step bound does not bound its time: on some goals
of this library it runs for more than a minute with a bound of 1,000 steps, so beside the other
provers it would hold a core long after a goal is proved. Steps are gnatprove's units, which it
converts to each prover's own resource limit. Proof warnings are still bounded by gnatprove's fixed
one second per warning goal; a warning is an error.

`proof_margin.sh` reads the results in `obj/release/gnatprove` and fails when a check needs more
than half of the step limit of the cheapest prover that proved it. On a clean run of the 11,889
checks proved by a prover, the largest share is 85.9%, the 99.9th percentile 26.4% and the 99th
percentile 8.9%. The 20 checks that need the most (share of the limit, steps, prover):

```text
   85.9%   25778 Z3       lw-heap_stream_lemmas.adb:70:22              VC_ASSERT
   40.0%   11991 Z3       lw-container_determined.adb:304:25           VC_PRECONDITION
   32.8%   32819 altergo  lw-heap_lemmas.ads:42:14                     VC_POSTCONDITION
   31.5%    9448 Z3       lw-container_determined.adb:112:61           VC_INDEX_CHECK
   31.4%   31354 altergo  lw-heap_write.adb:614:7                      VC_PRECONDITION
   29.2%    8772 CVC5     lw-container_determined.adb:577:7            VC_PRECONDITION
   27.9%    8376 Z3       lw-heap_frame_state.adb:259:22               VC_ASSERT
   27.8%    8347 Z3       lw-typed.adb:125:17                          VC_POSTCONDITION
   27.5%   27533 altergo  lw-container_write.ads:78:14                 VC_POSTCONDITION
   27.4%    8232 CVC5     lw-container_write.adb:411:7                 VC_PRECONDITION
   26.7%    8013 CVC5     lw-heap_write.adb:745:33                     VC_LOOP_INVARIANT_PRESERV
   26.4%    7931 CVC5     lw-heap_frame_state.adb:148:22               VC_ASSERT
   26.1%    7845 CVC5     lw-heap_frame_state.adb:298:22               VC_ASSERT
   25.7%    7710 CVC5     lw-heap_frame_state.adb:217:25               VC_ASSERT
   25.6%    7686 CVC5     lw-emit.ads:67:14                            VC_POSTCONDITION
   25.2%    7547 Z3       lw-container_determined.adb:403:25           VC_PRECONDITION
   23.1%    6925 Z3       lw-container_layout.adb:42:33                VC_LOOP_INVARIANT_PRESERV
   23.1%    6923 Z3       lw-emit.adb:381:25                           VC_ASSERT
   22.8%    6833 CVC5     lw-container_determined.adb:579:7            VC_PRECONDITION
   22.6%    6781 Z3       lw-types.adb:548:49                          VC_RANGE_CHECK
```

`lw-heap_stream_lemmas.adb:70` needs more than half of its limit, so `proof_margin.sh` fails on it.

`prove.sh` passes its arguments to both passes. `--memcached-server=file:DIR` keeps every result
of gnat2why and of each prover call in `DIR`, keyed by a hash of its input; with step limits a
cached result is the result the call would give again, so a run on unchanged sources takes
seconds, and a run after a change proves only the goals whose formulas changed. Without it,
`prove.sh` keeps its session in `obj/release/gnatprove` and proves again only the units that
changed.

CI runs the proof in its own workflow, `.github/workflows/spark-proof.yml`, when a file under
`native/rsrc/spark/` or `native/rsrc/include/` changes, and on manual dispatch, with the file cache
restored from and saved to the Actions cache, then runs `proof_margin.sh`.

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
