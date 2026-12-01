# labwright_rsrc in SPARK

The parser behind `../labwright_rsrc.h`: container, sections, heap walk, document tables and
emit, written in SPARK (`src`), with a C shim (`c/lw_shim.c`) that allocates, calls zlib and
exports the four functions of the header. `src/generated/lw-tables.ads` is written by
`tool/gen_doc_tables.dart`.

## From Ada

A SPARK client that brings its own storage calls the units of `src` directly; every one takes
its arrays from the caller and allocates nothing. `Lw.Container` reads the header and the
sections, `Lw.Inflate` the compressed ones, `Lw.Heap.Walk` fills the typed tables of
`Lw.Tables` (`Lw.Heap.Estimate` and `Stack_Bound` size them, and the walk reports the counts
it needs when they were too small), `Lw.Document.Compute` and `Seal` lay the rows out as one
block, and `Lw.Emit.Write` re-emits a file with edits. `Lw.Api` is the same calls with their results flattened to slots,
and `Lw.Abi` is `Lw.Api` over pointers and counts, for the shim. Not there yet: a typed reader
of the cells of a sealed block, and one typed call that parses a file into tables, which
`Lw.Api.Heap_Walk` does only behind its slots.

## Toolchain

`alire.toml` pins `gnat_native` 16.1.0, `gprbuild` 26.0.1 and `gnatprove` 16.1.0. Either put
their `bin` directories on `PATH`, or run every command below through `alr exec --`. The
library links the system zlib (`-lz`).

## Build, test, fuzz, bench

```sh
gprbuild -P labwright_rsrc.gpr -XLW_MODE=release    # lib/release: -O2, no run-time checks
gprbuild -P labwright_rsrc.gpr -XLW_MODE=checked    # lib/checked: every run-time check kept

gprbuild -P tests/tests.gpr -XLW_MODE=checked       # obj/tests/checked: lw_tests, lw_fuzz, lw_digest, lw_laws
obj/tests/checked/lw_tests
obj/tests/checked/lw_fuzz <directory> [rounds] [seed] [stride]
obj/tests/checked/lw_digest <corpus/vi> ../../test/doc_digests.txt
obj/tests/checked/lw_laws <corpus/vi> [../../test/corpus_snapshot.json]

gprbuild -P tests/oom/oom.gpr -XLW_MODE=checked     # obj/oom/checked: lw_oom
obj/oom/checked/lw_oom [files]

gprbuild -P bench/bench.gpr
obj/bench/lw-bench lib/release/liblabwright_rsrc.so <directory> [passes] [flags]
```

A test executable is linked against the library of its `LW_MODE` and finds it through its run
path, so `obj/tests/release` and `obj/tests/checked` run different libraries.

`lw_tests` repeats the library's unit tests through the C ABI. `lw_fuzz` mutates every VI of a
directory (whole files, heap bodies as loose sections, compressed streams in place, random
edits re-emitted and re-parsed), checks every document it gets back, and exits with a failure
status on an inconsistency or an escaped exception; run it against the `checked` build.
`lw_digest` computes the digest of `tool/doc_digest.dart` for every VI under a directory,
snippet PNGs included, and fails when a line of the digest file differs. `lw_laws` checks laws
over every VI of a directory and exits with a failure status naming the first one broken:
the container and its sections lie where the header says, an emit without edits is the file
(outside its data size word when that word is not the distance between the areas), an edit
that writes a section's own bytes changes nothing, a growing edit re-parses with the other
sections untouched and re-emits as itself, object spans nest inside their parents and their
heap body, references are grouped by owner, colours are 24 bits, and block sets and object
counts are those of the snapshot when one is given. `lw_oom` refuses each allocation of a
parse, a loose parse and an emit in turn, through a `malloc` that replaces the C library's in
that executable alone, and fails unless the call returns `LW_OUT_OF_MEMORY` or absorbs the
refusal, with nothing left allocated. The tests and tools are ordinary Ada and C, outside the
proved project.

To run the tests under the sanitizers, add
`-cargs:C -fsanitize=address,undefined -cargs:Ada -fsanitize=address -largs -fsanitize=address,undefined`
to the `gprbuild` of `tests/tests.gpr`; `lw_oom` replaces `malloc` and is not built that way.

## Prove

```sh
./prove.sh          # gnatprove --level=2 --timeout=30 --checks-as-errors=on --warnings=error --proof-warnings=on
./check_bans.sh     # no assumption, exemption or weakened switch anywhere in this directory
./check_bans.sh --self-test
```

`LW_PROVE_JOBS` sets the number of provers run at once, eight when unset.

`spark.adc` puts every unit of the project under `SPARK_Mode (On)`. `check_bans.sh` fails on

- `pragma Assume`, any `SPARK_Mode` other than that one pragma, `Annotate (GNATprove, ...)`,
  `pragma Warnings`, `Skip_Proof`, `Skip_Flow_And_Proof`, `Assertion_Policy`, `Check_Policy`,
  `Always_Terminates => False`, in any source, script or project of this directory;
- in `src`: `pragma Suppress` or `Unsuppress`, an unchecked conversion or deallocation, an
  address clause, `'Address`, `'Access`, `System.Storage_Elements`, an imported subprogram
  outside `lw-zlib.ads` (which must import exactly three), a foreign name outside
  `lw-zlib.ads` and `lw-abi.ads`;
- an array of `lw-abi.adb` used other than as `Name (0 .. Last_Of (Name_Count))`;
- a `prove.sh` that is not the one pinned `gnatprove` command, and any other mention of a
  switch that limits, replays or weakens a proof (`--mode`, `--level` other than 2,
  `--timeout` other than 30, `--prover`, `--steps`, `--memlimit`, `--limit-*`, `--replay`,
  `--output-msg-only`, `--function-sandboxing`, `--proof`, `--no-*`, `-A`, `-D`, `--RTS`);
- a project file other than the library's, the tests', the allocation test's and the bench's,
  a configuration pragma file other than `spark.adc`, a project that names, excludes or
  renames sources or is externally built, `-gnatp` anywhere but the release switches, a
  checked library without `-gnato` and `-gnatVa`;
- an Ada source outside the source directories, or a project file that no longer applies
  `spark.adc`.

## What is proved

- No run-time error in any unit: every index, range, overflow, division, discriminant and
  predicate check, at `--level=2`. The `release` build compiles without those checks on the
  strength of this.
- Termination of every subprogram (`Always_Terminates` on each package).
- No dead branch and no precondition that cannot hold, as far as `--proof-warnings=on` finds
  them. The words of a sealed block are written low byte first, and `Lw.Octets` does not
  compile for a target of the other order.
- A heap walk leaves at most one `object` row per `Min_Object_Bytes` walked, one row of any
  other heap table per `Min_Record_Bytes`, and one byte of `strings` per byte (`Lw.Heap.Within`).
- A heap walk never opens more frames than `Lw.Heap.Stack_Bound` gives for its sections: a
  walk over a stack that long is proved not to overflow. The shim first walks with
  `First_Stack_Depth` frames and walks again with the bound when that overflowed, so the
  overflow status is what selects the second walk, and the second walk cannot overflow.
- A heap walk writes a frame of its stack before it reads it: the stack has
  `Relaxed_Initialization` from `Lw.Abi` down, so nothing is assumed of the memory it arrives
  in.
- The owner of a selector capture has a frames payload, so `End_Selector_Ranges` and
  `End_Selector_Strings` take that as a precondition and no longer test it.
- Of `Lw.Consistency.Holds`, as postconditions of `Lw.Heap.Walk` (`Lw.Consistency.Walked`):
  the heaps tile the objects and name a section and a kind in range (`Heaps_Tiled`), every
  item's text lies inside the strings (`Items_Placed`), and so does every selector string's
  (`Selector_Strings_Placed`).
- An emit is one call (`Lw.Emit.Write`: sort, deflate, plan, fill, over the info area
  `Lw.Api.Emit_Write` read in the same call). When it
  reports the block filled and there are no edits, the block holds the file's length of bytes
  after its header, every one of them outside the data size word is the file's, the data size
  word reads the distance from the data area to the info area, and the bytes are the file's
  byte for byte when the file's own word reads the same (`Agrees`, `Canonical`, `Identical`).
  A file whose word reads otherwise is re-emitted with the distance in its place; `lw_laws`
  finds no such file in the corpus.
- A cell writer of `Lw.Document` reads back the value it wrote and leaves every byte outside
  the cell alone, and a word written to one row of a column leaves the words of its other rows
  as they were (`Other_Row_Kept`).

`Lw.Consistency.Holds` is the precondition of `Lw.Document.Seal`, and walking, grouping,
checking and sealing happen inside one call (`lw_spark_heap_walk`), so every document the
library seals satisfies it. The part not listed above is `Lw.Consistency.Checked`, which that
call evaluates over the rows before sealing, refusing the document when it fails; it is
checked, not proved: parents and sparse rows of the objects, reference ends, references
grouped by owner and owned by an object, objects, bounds, labels and payloads placed inside
their heap body and payload table by class, label, help and format spans inside the strings,
text run and item ranges, constant text, selector ranges of frames, foreign call text, and
plot names and colours tiled and grouped by graph. A document refused there is reported as
`LW_OUT_OF_MEMORY`, for want of a status of its own in the header.

Not stated: what the sealed block holds as a whole. That the columns of a layout do not
overlap is not yet stated, so the facts of the cell writers are not yet carried to "every cell
of the block reads the row field it was written from". Nor is anything stated of an emit with
edits beyond the absence of run-time errors.

Kept as run-time tests of what the shim hands back between calls: a section row whose body
does not lie inside its bytes is skipped by the walk, and table counts are compared with the
lengths given.

## Trust boundary

The proof covers the Ada of `src`. It does not cover, and therefore assumes:

1. **The shim.** `c/lw_shim.c` is C: it sizes and allocates every buffer from the counts the
   Ada reports, calls the entry points of `Lw.Abi` with the buffers of the calls before, tries
   again with the sizes a call reports when its buffers were too small, shrinks a block to its
   size with `realloc`, and frees. Nothing in it is proved; `lw_oom`, the sanitizers and the
   fuzzer test it. Its slot and scratch indices repeat the enumerations of `Lw.Api` by hand.
2. **Arrays from C.** Every array crosses as a pointer to its first element and an element
   count. On the Ada side the parameter is a constrained array over the whole index range with
   convention C, which the language passes as that pointer (Ada RM B.3(70)); `Lw.Abi` passes on
   the slice `0 .. count - 1` and refuses a count past the index range, and `check_bans.sh`
   fails when one of its arrays appears in any other form. Assumed of the caller: the pointer
   addresses `count` elements of the size `lw_spark_sizes` and `lw_spark_heap_sizes` report
   (the `Component_Size` of each array type) at the alignment `malloc` gives; an array written
   does not overlap another array of the call; a null pointer comes only with a count of zero.
   The shim passes, as arrays written, separate allocations or separate aligned parts of one
   allocation, and as arrays read, the caller's bytes or parts of the caller's document.
3. **Memory as it arrives.** The arrays the Ada fills hold whatever `malloc` left, and the
   sections and edits of a caller hold whatever the caller wrote. Every component of every
   such array but the frame stack is a full-range integer, so any bit pattern is a value of
   its type; the frame stack is proved written before it is read. The scalars that cross are
   64-bit words.
4. **zlib.** `lw_shim_inflate`, `lw_shim_deflate` and `lw_shim_deflate_bound` are imported
   with the contracts of `Lw.Zlib`, which have no postcondition: they write only `Target`,
   inside the span given, and `Produced`, change nothing else the Ada reads, and return. zlib
   itself is trusted to inflate and deflate correctly; a wrong stream is a wrong section body,
   not a run-time error.
5. **Layouts shared with C.** `Lw.Tables.Loose_Section` and `Lw.Tables.Edit` have convention C
   and the fields of `lw_loose_section` and `lw_edit`; both are generated from one schema. The
   sealed block is bytes the Ada places by offset, low byte first.
6. **The tools.** GNAT 16.1.0 compiles what GNATprove 16.1.0 reasons about, for a little-endian
   target where `size_t` is 64 bits and `uLong` holds a file length.
