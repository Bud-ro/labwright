# labwright_rsrc in SPARK

The parser behind `../labwright_rsrc.h`: container, sections, heap walk, document tables and
emit, written in SPARK (`src`), with a C shim (`c/lw_shim.c`) that allocates, calls zlib and
exports the four functions of the header. `src/generated/lw-tables.ads` is written by
`tool/gen_doc_tables.dart`.

## Toolchain

`alire.toml` pins `gnat_native` 16.1.0, `gprbuild` 26.0.1 and `gnatprove` 16.1.0. Either put
their `bin` directories on `PATH`, or run every command below through `alr exec --`. The
library links the system zlib (`-lz`).

## Build, test, fuzz, bench

```sh
gprbuild -P labwright_rsrc.gpr -XLW_MODE=release    # lib/release: -O2, no run-time checks
gprbuild -P labwright_rsrc.gpr -XLW_MODE=checked    # lib/checked: every run-time check kept

gprbuild -P tests/tests.gpr -XLW_MODE=checked       # lw_tests, lw_fuzz, lw_digest
LD_LIBRARY_PATH=lib/checked obj/tests/lw_tests
LD_LIBRARY_PATH=lib/checked obj/tests/lw_fuzz <directory> [rounds] [seed] [stride]
LD_LIBRARY_PATH=lib/checked obj/tests/lw_digest <corpus/vi> ../../test/doc_digests.txt

gprbuild -P bench/bench.gpr
obj/bench/lw-bench lib/release/liblabwright_rsrc.so <directory> [passes] [flags]
```

`lw_tests` repeats the library's unit tests through the C ABI. `lw_fuzz` mutates every VI of a
directory (whole files, heap bodies as loose sections, compressed streams in place, random
edits re-emitted and re-parsed), checks every document it gets back, and exits with a failure
status on an inconsistency or an escaped exception; run it against the `checked` build.
`lw_digest` computes the digest of `tool/doc_digest.dart` for every VI under a directory,
snippet PNGs included, and fails when a line of the digest file differs. The tests and tools
are ordinary Ada, outside the proved project.

## Prove

```sh
./prove.sh          # gnatprove --level=2 --timeout=30 --checks-as-errors=on --warnings=error
./check_bans.sh     # no assumption, exemption or weakened switch anywhere in this directory
./check_bans.sh --self-test
```

`spark.adc` puts every unit of the project under `SPARK_Mode (On)`. `check_bans.sh` fails on
`pragma Assume`, any `SPARK_Mode` other than that one pragma, `Annotate (GNATprove, ...)`,
`pragma Warnings`, `Skip_Proof`, `Skip_Flow_And_Proof`, a proof-weakening switch, an Ada source
outside the source directories, or a project file that no longer applies `spark.adc`.

## What is proved

- No run-time error in any unit: every index, range, overflow, division, discriminant and
  predicate check, at `--level=2`. The `release` build compiles without those checks on the
  strength of this.
- Termination of every subprogram (`Always_Terminates` on each package).
- A heap walk leaves at most one `object` row per `Min_Object_Bytes` walked, one row of any
  other heap table per `Min_Record_Bytes`, and one byte of `strings` per byte (`Lw.Heap.Within`).
- An emit without edits plans segments that tile the data area and fills a block of the file's
  length whose every byte outside the data size word is the file's (`Lw.Emit`).

Checked when a document is sealed, not proved: `Lw.Consistency.Holds`, the precondition of
`Lw.Document.Seal` (parents, sparse rows, payload rows by class, reference ends, references and
plots grouped by owner, heaps tiling the objects, spans inside heap bodies and the strings,
ranges inside their tables). `Lw.Api.Seal` evaluates it over the rows and refuses the document
when it fails.

## Trust boundary

The proof covers the Ada of `src`. It does not cover, and therefore assumes:

1. **The shim.** `c/lw_shim.c` is C: it sizes and allocates every buffer from the counts the
   Ada reports, calls the entry points of `Lw.Abi` in order, and frees. Nothing in it is proved.
2. **Arrays from C.** Every array crosses as a pointer to its first element and an element
   count. On the Ada side the parameter is a constrained array over the whole index range with
   convention C, which the language passes as that pointer (Ada RM B.3(70)); `Lw.Abi` slices
   `0 .. count - 1` and uses nothing else, and refuses a count past the index range. Assumed
   of the caller: the pointer addresses `count` elements of the size `lw_spark_sizes` and
   `lw_spark_heap_sizes` report (the `Component_Size` of each array type) at the alignment
   `malloc` gives; the arrays written do not overlap one another or the arrays read; a null
   pointer comes only with a count of zero.
3. **Uninitialised scratch.** The arrays the Ada fills arrive holding whatever `malloc` left.
   Every component of every table row is a full-range integer, so any bit pattern is a value
   of its type and the proof assumes nothing false of them. The frame stack of the heap walk
   is the exception: `Lw.Heap.Frame` has a ranged field, a predicate and a discriminant. The
   walk writes a frame before it reads it, but that is not proved.
4. **zlib.** `lw_shim_inflate`, `lw_shim_deflate` and `lw_shim_deflate_bound` are imported
   with the contracts of `Lw.Zlib`: they write only `Target`, inside the span given, and
   terminate. zlib itself is trusted to inflate and deflate correctly.
5. **Layouts shared with C.** `Lw.Tables.Loose_Section` and `Lw.Tables.Edit` have convention C
   and the fields of `lw_loose_section` and `lw_edit`; both are generated from one schema. The
   sealed block is bytes the Ada places by offset, in host byte order.
6. **The tools.** GNAT 16.1.0 compiles what GNATprove 16.1.0 reasons about, for a target where
   `size_t` is 64 bits.
