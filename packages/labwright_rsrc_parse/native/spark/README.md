# labwright_rsrc in SPARK

The parser behind `../labwright_rsrc.h`: container, sections, heap walk, document tables and
emit, written in SPARK (`src`), with a C shim (`c/lw_shim.c`) that allocates, calls zlib (or
libdeflate) and exports the four functions of the header. `src/generated/lw-tables.ads` and
`c/lw_api.h` are written by `tool/gen_doc_tables.dart`, the first from the schema and the
second from the `Slot` and `Scratch` enumerations of `src/lw-api.ads`.

## From Ada

A SPARK client that brings its own storage calls the units of `src` directly; every one takes
its arrays from the caller and allocates nothing. `Lw.Container` reads the header and the
sections, `Lw.Inflate` the compressed ones, `Lw.Heap.Walk` fills the typed tables of
`Lw.Tables` (`Lw.Heap.Estimate` and `Stack_Bound` size them, and the walk reports the counts
it needs when they were too small; `Lw.Heap_Section` walks one section over its stack of open
objects and `Lw.Heap_Records` reads one record into the object on top of it), `Lw.Groups.Group_Refs` and `Group_Plots` order the
references by owner and the plot rows by graph, `Lw.Document.Compute` and `Seal` lay the rows
out as one block, and `Lw.Emit.Write` re-emits a file with edits. `Lw.Counting` is the
counting theory the grouping is proved with. `Lw.Api` is the same calls with their results flattened to slots,
and `Lw.Abi` is `Lw.Api` over pointers and counts, for the shim. `Lw.Reader` reads a sealed
block: `Check` decides `Readable`, and `Rows`, `Byte_Cell`, `Half_Cell`, `Word_Cell` and
`Double_Cell` take it as their precondition together with the scalar of the column and the row
being inside it. Not there yet: one typed call that parses a file into tables, which
`Lw.Api.Heap_Walk` does only behind its slots.

## Toolchain

`alire.toml` pins `gnat_native` 16.1.0, `gprbuild` 26.0.1 and `gnatprove` 16.1.0. Either put
their `bin` directories on `PATH`, or run every command below through `alr exec --`. The
library links the system zlib (`-lz`), or the system libdeflate (`-ldeflate`) when built with
`-XLW_CODEC=libdeflate`.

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

gprbuild -P labwright_rsrc.gpr -XLW_MODE=release -XLW_CODEC=libdeflate   # lib/release-libdeflate
```

`LW_CODEC` is `zlib` unless set. With `libdeflate` every directory above carries the suffix
`-libdeflate` (`lib/checked-libdeflate`, `obj/tests/checked-libdeflate`, ...). The two inflate
the 9252 files of the corpus to the same documents (`lw_digest`), and 108 875 parses of corpus
files with bytes of a compressed stream flipped gave the same status and the same block under
both. They differ on one crafted stream of `lw_tests`: a dynamic block whose code leaves a
codeword unused, and uses it. zlib refuses it and the section stays stored; libdeflate 1.19
decodes it and the section is compressed. `lw_tests` therefore passes 34 of 34 with zlib and
33 of 34 with libdeflate, and zlib is the default. Two passes over the 8375 VIs of the corpus
take 2.8 s with zlib and 1.8 s with libdeflate.

A test executable is linked against the library of its `LW_MODE` and finds it through its run
path, so `obj/tests/release` and `obj/tests/checked` run different libraries.

`lw_tests` repeats the library's unit tests through the C ABI. `lw_fuzz` mutates every VI of a
directory (whole files, heap bodies as loose sections, compressed streams in place, random
edits re-emitted and re-parsed), checks every document it gets back, and exits with a failure
status on an inconsistency or an escaped exception; run it against the `checked` build.
`lw_digest` computes the digest of `tool/doc_digest.dart` for every VI, library (`.llb`) and
palette menu (`.mnu`) under a directory, snippet PNGs included, and fails when a line of the
digest file differs. `lw_laws` checks laws over the same files and exits with a failure status
naming the first one broken. Of the container: the header, the data area and the info area
follow one another, the info area opens with a copy of the header, the block list follows the
subheader and every one of its entries is listed, the descriptor runs lie back to back from
the end of the block list to the name table, which starts at the offset the subheader stores,
every descriptor names a section inside the file and every section row is its descriptor,
section ids rise along a block, the third word of a descriptor is zero, every name offset
starts a string of the Pascal strings that tile the name table and every string is named, the
save record is named at offset 0 and the container name is that string, and a `VINS` directory
counts its instances and names each in order. Of an emit: one without edits is the file
(outside its data size word when that word is not the distance between the areas), an edit
that writes a section's own bytes changes nothing, and an edit (the lowest section grown by
five bytes packed and realigned and halved realigned, the highest grown realigned) re-parses
to the same rows with the same tag, index, id, name offset, name and last word, the same
stored bytes outside the edited row, re-emits as itself, and leaves every descriptor naming
the same bytes. Of the heaps: object spans nest inside their parents and their heap body,
references are grouped by owner, colours are 24 bits, and block sets and object counts are
those of the snapshot when one is given. Two exceptions are pinned and counted in its report:
the words after the header copy differ from 0, 0 and 32 only in libraries (28 files), and the
last word of a descriptor, not yet decoded, is non-zero only in the one LabVIEW 7.0 file
(1876 descriptors). `lw_oom` refuses each allocation of a
parse, a loose parse and an emit in turn, through a `malloc` that replaces the C library's in
that executable alone, and fails unless the call returns `LW_OUT_OF_MEMORY` or absorbs the
refusal, with nothing left allocated. The tests and tools are ordinary Ada and C, outside the
proved project.

To run the tests under the sanitizers, add
`-cargs:C -fsanitize=address,undefined -cargs:Ada -fsanitize=address -largs -fsanitize=address,undefined`
to the `gprbuild` of `tests/tests.gpr`; `lw_oom` replaces `malloc` and is not built that way.

## Prove

```sh
./prove.sh          # gnatprove --level=2 --steps=200000 --timeout=120 --checks-as-errors=on --warnings=error --proof-warnings=on
./check_bans.sh     # no assumption, exemption or weakened switch anywhere in this directory
./check_bans.sh --self-test
```

`spark.adc` puts every unit of the project under `SPARK_Mode (On)`. `check_bans.sh` fails on

- `pragma Assume`, any `SPARK_Mode` other than that one pragma, `Annotate (GNATprove, ...)`,
  `pragma Warnings`, `Skip_Proof`, `Skip_Flow_And_Proof`, `Assertion_Policy`, `Check_Policy`,
  `Always_Terminates => False`, in any source, script or project of this directory;
- in `src`: `pragma Suppress` or `Unsuppress`, an unchecked conversion or deallocation, an
  address clause, `'Address`, `'Access`, `System.Storage_Elements`, an imported subprogram
  outside `lw-zlib.ads` (which must import exactly three), a foreign name outside
  `lw-zlib.ads` and `lw-abi.ads`;
- an array of `lw-abi.adb` used other than as `Name (0 .. Last_Of (Name_Count))`, anything
  declared in `lw-abi.adb` beside its exported procedures (a local object, a renaming, a
  block, a nested subprogram, an instance), and an array parameter of `lw-abi.ads` that its
  own `_Count : U64` does not follow; a `Counted`, `Last_Of`, `Last_Index` or `Max_Offset`
  other than the pinned definitions, or an `All_*` array that does not span `0 .. Last_Index`;
  an entry point whose parameters in `c/lw_shim.c` are not, name for name and in order, those
  `lw-abi.ads` exports;
- a `prove.sh` that is not the one pinned `gnatprove` command, and any other mention of a
  switch that limits, replays or weakens a proof (`--mode`, `--level` other than 2,
  `--steps` other than 200000, `--timeout` other than 120, `--prover`, `--memlimit`,
  `--limit-*`, `--replay`, `--output-msg-only`, `--function-sandboxing`, `--proof`, `--no-*`, `-A`, `-D`, `--RTS`);
- a project file other than the library's, the tests', the allocation test's and the bench's,
  a configuration pragma file other than `spark.adc`, a project that names, excludes or
  renames sources or is externally built, `-gnatp` anywhere but the release switches, a
  checked library without `-gnato` and `-gnatVa`;
- an Ada source outside the source directories, or a project file that no longer applies
  `spark.adc`.

A prover stops at 200 000 steps, which are counted the same on any machine, or at 120 s. In
the last full run (9263 checks, none unproved, 39 minutes on sixteen busy cores) the most
steps a successful proof used was 94 049, so each is proved inside half the step limit. The
longest took 155 s of wall time on the busy machine, the postcondition of
`Lw.Heap_Section.Top_Plain`, which one prover finds in 64 132 steps and the other two do not
find: it is the check to restructure first. Both limits only bound the search:
a check no prover finishes inside them is reported unproved, and unproved checks are errors.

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
  (`Selector_Strings_Placed`), every constant's (`Constants_Placed`) and every foreign call's
  library path and entry point (`Calls_Placed`); the parent of an object is an earlier row or
  none, and its bounds, colour and detail rows are none or lie inside their tables
  (`Rows_Linked`). The walk also proves of the rows as it leaves them, before they are
  grouped, that every reference names an object and every plot name and colour a graph, the
  names with their text inside the strings (`Lw.Heap.Sources_Owned`). The walk carries these
  as invariants of its tables and of its stack: every open object's rows are linked and its
  texts placed (`Frame_Sound`), and the link fields and text spans of a row are written when
  its object opens, so the tables hold them before the object closes.
- An emit is one call (`Lw.Emit.Write`: sort, deflate, plan, fill, over the info area
  `Lw.Api.Emit_Write` read in the same call). When it
  reports the block filled and there are no edits, the block holds the file's length of bytes
  after its header, every one of them outside the data size word is the file's, the data size
  word reads the distance from the data area to the info area, and the bytes are the file's
  byte for byte when the file's own word reads the same (`Agrees`, `Canonical`, `Identical`).
  A file whose word reads otherwise is re-emitted with the distance in its place; `lw_laws`
  finds no such file in the corpus.
- A cell writer of `Lw.Document` reads back the value it wrote and leaves every byte outside
  the cell alone.
- `Lw.Reader.Check` returns exactly `Readable`: every column of the block lies inside it at the
  length its header gives. The cell readers index inside the block under that precondition.

- Of `Lw.Consistency.Holds`, as postconditions of `Lw.Groups.Group_Refs` and `Group_Plots`:
  the reference ends rise from zero to the number of references (`Refs_Tiled`), the references
  between two ends have that object as owner (`Refs_Grouped`), every grouped reference has an
  object as owner (`Refs_Owned`), the plot names and colours tile the graphs (`Graphs_Tiled`)
  and those of a graph have it as owner, the names with their text inside the strings
  (`Plot_Names_Grouped`, `Plot_Colors_Grouped`). Each grouping counts its rows by owner itself
  and is proved against `Lw.Counting`: `Count` and `Below` are the numbers of rows with one
  owner and with a lower owner, and a bucket starts at `Below`. Their precondition, that
  every walked reference names an object and every walked plot name and colour a graph, is the
  postcondition of the walk above (`Lw.Heap.Sources_Are_Owned` restates it over the rows
  `Lw.Api.Heap_Walk` hands to the grouping), so the six are proved of every document the
  library seals and nothing of them is evaluated.

`Lw.Consistency.Holds` is the precondition of `Lw.Document.Seal`, and walking, grouping,
checking and sealing happen inside one call (`lw_spark_heap_walk`), so every document the
library seals satisfies it. What is evaluated at run time, not proved, is
`Lw.Consistency.Checked` over the rows before sealing: objects, bounds, labels and payloads
placed inside their heap body and payload table by class (`Heap_Objects_Placed`), label, help
and format spans inside the strings and text run and item ranges (`Details_Placed`), and
selector ranges of frames (`Frames_Placed`). A document it refuses is reported as
`LW_INTERNAL_FAULT` with the detail `LW_FAULT_INCONSISTENT_ROWS`.

`LW_INTERNAL_FAULT` is what the library returns when it refuses a result of its own; its
detail is an `lw_fault`. `LW_FAULT_BAD_COUNTS`: a count the shim passed does not match the
arrays or the counts of the call before (`Lw.Abi`, `Lw.Api`, `Lw.Emit.Prepare` and `Write`).
`LW_FAULT_INCONSISTENT_ROWS`: `Lw.Consistency.Checked` failed. `LW_FAULT_DEFLATE_FAILED`: the
compressor failed inside the bound it gave. `LW_FAULT_WALKS_EXHAUSTED` and
`LW_FAULT_WRITES_EXHAUSTED`: the shim's last retry still asked for more room, or a write
reported its block neither filled nor too small. None is reachable from a file unless the
library is wrong; the proof does not show that, because the shim is not proved and
`Checked` is evaluated. `LW_OUT_OF_MEMORY` remains for a refused allocation and for a document
or a deflate bound too large to size. Loose sections over a file past `LW_MAX_FILE_BYTES` or
an inflated arena past `LW_MAX_INFLATED_BYTES` are `LW_TOO_LARGE`.

Not stated: what the sealed block holds as a whole. That the columns of a layout do not
overlap is not yet stated, so the facts of the cell writers are not yet carried to "every cell
of the block reads the row field it was written from", and `Lw.Reader` states where a cell is
read, not what it holds. Nor is anything stated of an emit with edits beyond the absence of
run-time errors: that the sections keep their bytes and the descriptors follow them is a law
of `lw_laws` over the corpus, not a postcondition. `Lw.Keyed.Sort` has no postcondition
either, so nothing proved depends on the order it leaves.

Kept as run-time tests of what the shim hands back between calls: a section row whose body
does not lie inside its bytes is skipped by the walk, and table counts are compared with the
lengths given.

## Trust boundary

The proof covers the Ada of `src`. It does not cover, and therefore assumes:

1. **The shim.** `c/lw_shim.c` is C: it sizes and allocates every buffer from the counts the
   Ada reports, calls the entry points of `Lw.Abi` with the buffers of the calls before, tries
   again with the sizes a call reports when its buffers were too small, shrinks a block to its
   size with `realloc`, and frees. Nothing in it is proved; `lw_oom`, the sanitizers and the
   fuzzer test it. Its slot and scratch indices come from `c/lw_api.h`, generated from the
   enumerations of `Lw.Api`; CI fails when the generator leaves a difference. `check_bans.sh`
   fails when the entry points it declares do not have the parameters `lw-abi.ads` exports.
2. **Arrays from C.** Every array crosses as a pointer to its first element and an element
   count. On the Ada side the parameter is a constrained array over the whole index range with
   convention C, which the language passes as that pointer (Ada RM B.3(70)); `Lw.Abi` passes on
   the slice `0 .. count - 1` and refuses a count past the index range, and `check_bans.sh`
   fails when one of its arrays appears in any other form, when `lw-abi.adb` declares anything
   of its own, or when an array parameter lacks its count. Assumed of the caller: the pointer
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
4. **zlib or libdeflate.** `lw_shim_inflate`, `lw_shim_deflate` and `lw_shim_deflate_bound`
   are imported with the contracts of `Lw.Zlib`, which have no postcondition: they write only
   `Target`, inside the span given, and `Produced`, change nothing else the Ada reads, and
   return. The library linked is trusted to inflate and deflate correctly; a wrong stream is a
   wrong section body, not a run-time error. Which sections count as compressed is its
   verdict on the stream: the two differ on the crafted stream described under the build.
5. **Layouts shared with C.** `Lw.Tables.Loose_Section` and `Lw.Tables.Edit` have convention C
   and the fields of `lw_loose_section` and `lw_edit`; both are generated from one schema. The
   sealed block is bytes the Ada places by offset, low byte first.
6. **The tools.** GNAT 16.1.0 compiles what GNATprove 16.1.0 reasons about, for a little-endian
   target where `size_t` is 64 bits and `uLong` holds a file length.
