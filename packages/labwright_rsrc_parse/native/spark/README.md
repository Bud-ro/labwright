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
- A heap walk never opens more frames than `Lw.Heap.Stack_Bound` gives for its sections: a
  walk over a stack that long is proved not to overflow. The shim first walks with
  `First_Stack_Depth` frames and walks again with the bound when that overflowed, so the
  overflow status is what selects the second walk, and the second walk cannot overflow.
- The owner of a selector capture has a frames payload, so `End_Selector_Ranges` and
  `End_Selector_Strings` take that as a precondition and no longer test it.
- Of `Lw.Consistency.Holds`, as postconditions of `Lw.Heap.Walk` (`Lw.Consistency.Walked`):
  the heaps tile the objects and name a section and a kind in range (`Heaps_Tiled`), every
  item's text lies inside the strings (`Items_Placed`), and so does every selector string's
  (`Selector_Strings_Placed`).
- An emit without edits plans segments that tile the data area and fills a block of the file's
  length whose every byte outside the data size word is the file's; the data size word reads
  the distance from the data area to the info area, and the block is the file byte for byte
  when the file's own word reads the same (`Lw.Emit.Fill`, `Canonical`, `Identical`). The plan
  and the fill are two calls of the shim, so the two statements are joined by assumption 1.

`Lw.Consistency.Holds` is the precondition of `Lw.Document.Seal`, and walking, grouping,
checking and sealing happen inside one call (`lw_spark_heap_walk`), so every document the
library seals satisfies it. The part not listed above is `Lw.Consistency.Checked`, which that
call evaluates over the rows before sealing, refusing the document when it fails; it is
checked, not proved: parents and sparse rows of the objects, reference ends, references
grouped by owner and owned by an object, objects, bounds, labels and payloads placed inside
their heap body and payload table by class, label, help and format spans inside the strings,
text run and item ranges, constant text, selector ranges of frames, foreign call text, and
plot names and colours tiled and grouped by graph.

Not stated: what the sealed block holds. `Lw.Document.Seal` is proved free of run-time errors,
so every write lies inside the block, but it has no postcondition: that a cell read back
equals the row field it was written from is not yet stated or proved.

Kept as run-time tests of what the shim hands back between calls: a section row whose body
does not lie inside its bytes is skipped by the walk, and table counts are compared with the
lengths given.

## Trust boundary

The proof covers the Ada of `src`. It does not cover, and therefore assumes:

1. **The shim.** `c/lw_shim.c` is C: it sizes and allocates every buffer from the counts the
   Ada reports, calls the entry points of `Lw.Abi` in order with the buffers of the calls
   before, shrinks a sealed block to its size with `realloc`, and frees. Nothing in it is
   proved.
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
