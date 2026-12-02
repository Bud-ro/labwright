# labwright_rsrc cells in SPARK

A reader and a writer of RSRC images over a cell document, written in SPARK (`src`), with the
proof that a file the reader accepts is written back byte for byte. It covers the container
(header, header copy, data area, block list, descriptors, name table, the bytes after it) and
the bodies of `BDHb` and `FPHb` sections as nested heap records. Every other section body is
one opaque cell. Equality is over inflated content: the caller inflates compressed sections
before parsing, and nothing in `src` inflates or deflates.

The document is caller-owned arrays: a `Store` of cells (`Lw.Cells.Cell`: kind, lead, tag and
two words), a byte `Pool` the cells point into, and scratch arrays. Nothing in `src` allocates.
A cell is a value (`Int`, `Scalar`, `Ref`, `Open`, `Item`, `Rect`, `Real`), bytes in the pool
(`Opaque`, `Text`, `Typed_Array`, `Counted`, `Counted_Text`, `Words`), or a parent whose
children are a run of the store (`List`, `Image`, `Block`, `Section`, `Heap`, `Nest`,
`Typed_List`). Every byte a cell writes is given by one function, `Lw.Cells.Denote`; a byte
of the file that no cell holds is implied by a closed set of rules (lengths, offsets, pads,
the header copy, heap length words, record heads), and a file that breaks such a rule keeps
the deviation as a stored cell (a stale header copy, a stored pad, a trailer, a stored heap
length word).

## Units

| unit | role |
|---|---|
| `Lw.Cells` | cells, their sizes and the bytes they denote; `Sound`, `Encodes` and its lemmas; a record's writer (`Put_Record`) and matcher (`Record_Matches`) |
| `Lw.Cells.Writer` | `Measure` and `Put` of a cell tree, one pass, a heap's length word written when its run closes |
| `Lw.Records` | heap record leads, framing shapes and tag fields |
| `Lw.Descriptors` | the 20-byte section descriptor |
| `Lw.Images` | the image cell: its parts, layout and `Image_Encodes` |
| `Lw.Images.Writer` | `Emit` |
| `Lw.Images.Reader` | `Decode` (with or without the per-record gate); `Parse`: decode, emit into scratch and compare, and on a mismatch the same with the per-record gate |
| `Lw.Heaps` | the heap body decoder |
| `Lw.Images.Round_Trip` | parse then emit, as one proved procedure |
| `Lw.Images.Frames`, `Determined`, `Read_Back` | ghost lemmas |

## The theorem

`src/lw-images-round_trip.ads`:

```ada
procedure Lw.Images.Round_Trip
  (File : Bytes; S : in out Store; Cell_Count : out Offset; Pool : in out Bytes; Byte_Count : out Offset;
   Order : in out Words; Sec_Rels : in out Words; Name_Offsets : in out Words; Kids : in out Store;
   Counts : in out Heaps.Tally; Scratch : in out Bytes; Root : out Position; Parsed : out Status;
   B : in out Bytes; Emitted : out Status)
with
  Pure,
  Always_Terminates,
  Pre  => Scratch'Length = File'Length and then B'Length = File'Length,
  Post =>
    Cell_Count <= S'Length
    and then Byte_Count <= Pool'Length
    and then (if Parsed = Ok then Root < Cell_Count and then Emitted = Ok and then B = File);
```

Its body calls `Reader.Parse`, `Writer.Emit` of the parsed document into `B`, and
`Determined.Lemma_Image_Determined`. It rests on these contracts:

```ada
--  Lw.Images.Writer.Emit
Post =>
  (if Result = Ok
   then Image_Encodes (S, Pool, R, B)
        and then Sec_Rels'Length >= Section_Count (S, R) and then Name_Offsets'Length >= Section_Count (S, R))
  and then
  (if Well_Formed (S, Pool, R) and then B'Length = Image_End (S, R)
      and then Sec_Rels'Length >= Section_Count (S, R) and then Name_Offsets'Length >= Section_Count (S, R)
   then Result = Ok);

--  Lw.Images.Reader.Parse
Pre  => Scratch'Length = File'Length,
Post => Cell_Count <= S'Length and then Byte_Count <= Pool'Length
        and then (if Result = Ok
                  then Root < Cell_Count
                       and then Image_Encodes (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, File)
                       and then Sec_Rels'Length >= Section_Count (S (0 .. Cell_Count - 1), Root)
                       and then Name_Offsets'Length >= Section_Count (S (0 .. Cell_Count - 1), Root));

--  Lw.Images.Determined.Lemma_Image_Determined
Pre  => Image_Encodes (S, Pool, R, X) and then Image_Encodes (S, Pool, R, Y),
Post => X = Y;
```

`Image_Encodes (S, Pool, R, B)` is `Well_Formed` (the image cell is shaped, every cell is
`Sound`, the data and name orders are permutations, the areas fit in 32 bits, the blocks
account for every section) and `B'Length = Image_End`, and every area of `B` holds what the
document gives it: the header, the header copy or the stored copy, each section's length word,
body and pad, the info words, the block entries, each descriptor, each name and the trailer.
A body is `Encodes (S, Pool, I, B, At)`: every byte of the cell's extent equals `Denote`.

`Lw.Cells.Sound` is, for every cell, `Leaf_Sound` (the cell's own fields: pool bounds, widths,
value ranges, length forms; `Heap_Sound` for the heap kinds) and `Frame_Sound` (a typed list's
children are items, a nest has a first child whose lead opens a frame, a heap whose length
word is stored starts with a be32 int). `Emit` evaluates `Shaped` and `Sound`.

## What is proved, evaluated and not stated

| proved from the code | evaluated at run time, or held by a corpus law | not stated |
|---|---|---|
| No run-time error in any unit (index, range, overflow, division, predicate), at `--level=2`; the release build drops the checks on that strength | `Parse`'s gate: the document is emitted into `Scratch` and compared with `File`; its consequence, `Image_Encodes` of the file, is proved | That the decoder builds any particular document: `Decode` and `Lw.Heaps.Decode_Body` carry bounds only |
| Termination of every subprogram (`Always_Terminates`) | The per-record gate of the heap decoder, run when `Parse` retries: a record whose cell does not reproduce its source bytes is one opaque cell. That the gate's test is exactly `Leaf_Sound`, the size and `Leaf_Byte` of every byte equal to the source is proved (`Leaf_Reproduces`); `Leaf_Byte` is the denotation itself | `parse (emit (doc)) = doc`, and a normal form for documents |
| Every cell kind's bytes are a function of the cell (`Denote`); `Encodes` fixes every byte of a cell's extent (`Lemma_Encodes_Unique`) and survives writes outside it (`Lemma_Encodes_Frame`) | `Shaped` and `Sound` inside `Emit`; the proof shows that test is exact, so `Emit` refuses exactly the documents that are not well formed or do not fit | That `Denote` equals the Zig cell encoder: held by unit tests with bytes computed from the Zig encoder for every kind and form, and by both libraries' gates passing the same 55,084,882 corpus records |
| `Measure = Size`; `Put` writes `Encodes` and nothing outside the extent, for every cell tree; `Put_Record` writes `Record_Byte` of every byte of a record; `Is_Sound = Sound` | That the stored orders are permutations: `Emit`'s mark-and-cover check, proved to decide `Orders_Valid` | Read-back of heap cells, of the three container deviations and of name bytes |
| `Emit` sound (`Ok` implies `Image_Encodes`) and complete (`Well_Formed` and the right sizes imply `Ok`) | The corpus law below: every accepted image, deviated image and class control round-trips, checked by the driver as well as by the postcondition | Anything about inflation or deflation (outside the theorem by construction) |
| `Image_Encodes` determines the image (`Lemma_Image_Determined`) | Unit tests (`cells_units`, 41 checks) of the paths the corpus does not reach | That a value means what its name says, or that LabVIEW loads an emitted file |
| `Parse`: `Ok` implies `Image_Encodes` of the file | Inflation, and the container rewrite that makes the inflated image (test driver, libdeflate) | Nested `VINS` images as cells: a `VINS` body is opaque in its parent |
| `Round_Trip`: a file `Parse` accepts is emitted back to itself, and `Emit` cannot refuse it | | |
| Every value cell the container owns reads back from any image that encodes the document: header and info words, block entries, descriptors, opaque bodies (`Lw.Images.Read_Back`) | | |

## Trusted

1. **The toolchain.** GNAT 16.1.0 compiles what GNATprove 16.1.0 (with Alt-Ergo, CVC5 and
   Z3 as it ships them) reasons about. The proof is of the Ada of `src` only.
2. **The test drivers.** `tests` is ordinary Ada outside the proved project, built with
   assertions (`-gnata`), except the benchmark, which is built with the release switches.
   They import libdeflate (`libdeflate_zlib_decompress_ex`), link `-ldeflate`, and allocate.
3. **libdeflate**, in the drivers only: it inflates each section whose payload is a zlib
   stream (byte 4 is `0x78`, the declared length at most 64 MiB and at most 1,032 times the
   stream), accepted only when it yields exactly the declared length and consumes the whole
   stream. The driver then rewrites the container around the inflated bodies. Nothing of this
   is proved, and the theorem does not mention it.

## Build, test, bench

`../spark/alire.toml` pins the toolchain: `gnat_native` 16.1.0, `gprbuild` 26.0.1 and
`gnatprove` 16.1.0. Put their `bin` directories on `PATH`. The drivers need libdeflate
(`libdeflate-dev`).

```sh
gprbuild -P tests/tests.gpr -XLW_MODE=checked     # library with every run-time check, -gnato -gnatVa
gprbuild -P tests/tests.gpr -XLW_MODE=release     # library at -O3 -gnatp -gnatn

obj/tests/checked/cells_units
find -L "$PWD/corpus/vi" -type f | LC_ALL=C sort > list.txt
obj/tests/checked/cells_round_trip list.txt [limit]
obj/tests/release/cells_bench list.txt INFLATE|DECODE|RECORDS|PARSE|EMIT [passes]
```

`cells_round_trip` takes every file of the list: a raw RSRC file, the `niVI` chunk of a
snippet PNG, or the private-data control of an `.lvclass` (its `FlattenedPrivateDataCTL`
property, 6-bit decoded). It inflates the image, runs `Round_Trip`, and checks
`Emitted = Ok and B = File` itself. It also runs every inflated `VINS` body that is an RSRC
image, to depth 8, and a deviated variant of every top-level image (the pad after the data
dropped, four zero bytes appended, the copy's creator changed when there was no pad, the first
heap's length word raised by 4). It prints the results per input class and the heap tallies.

`cells_bench` reads the files of the list whose names end in `.vi`, `.ctl`, `.vim`, `.vit` or
`.ctt` (any case), takes the `niVI` chunk of a PNG, and times one stage on the thread CPU
clock (`Ada.Execution_Time`), per file, including the stage's allocation and release:
`INFLATE` (inflate and rewrite the container), `DECODE` (`Lw.Images.Reader.Decode` of the
inflated image without the per-record gate), `RECORDS` (the same with the gate), `PARSE`
(`Lw.Images.Reader.Parse`) or `EMIT` (`Lw.Images.Writer.Emit` of a document parsed untimed,
into a fresh buffer). It prints seconds per pass and stored megabytes per CPU second.

## Prove

```sh
./prove.sh                  # gnatprove -P cells.gpr -j0 --level=2 --steps=200000 --timeout=120 ...
./check_bans.sh
./check_bans.sh --self-test
```

`spark.adc` is the single `pragma SPARK_Mode (On)`. `check_bans.sh` fails on `pragma Assume`,
`Annotate (GNATprove, ...)`, `pragma Warnings`, `Skip_Proof`, `Skip_Flow_And_Proof`,
`SPARK_Mode` anywhere but `spark.adc` or set to `Off`, `Assertion_Policy`, `Check_Policy`,
`Always_Terminates => False`, and on a switch that weakens or limits a proof (`--mode`,
`--level` other than 2, `--steps` other than 200000, `--timeout` other than 120, `--prover`,
`--limit-*`, `--replay`, `--memlimit`, `--no-*`, ...) in any source, script or project of this
directory. In `src` it also fails on `pragma Suppress`, an unchecked conversion, an address,
an access, an imported subprogram or a foreign name. It fails when `prove.sh` is not the one
pinned command, when a project file other than `cells.gpr` and `tests/tests.gpr` exists or
excludes or renames sources, when the checked library lacks `-gnato` or `-gnatVa`, or when
`-gnatp` appears other than in the release switches. `--self-test` plants each banned form in
a copy and fails unless it is caught.

The last forced run (`obj/release/gnatprove` removed, then `./prove.sh`): **5,529 checks**
(5,042 by the provers, 487 by flow analysis), **none unproved**, **826 s** of wall time on
sixteen cores shared with other work (load average 0.9 at the start, 20 at the end), 4,863
prover seconds over all attempts. A check's cost is the fewest steps any prover needed for
its hardest goal; the largest is **8,848**, an assertion in `Lw.Cells.Put_Words_Head` (the
three bytes of one element of a long word array), so every check proves inside a twentieth of
the step limit. Per unit:

| unit | checks | flow | largest | prover s |
|---|---|---|---|---|
| `Lw.Images.Writer` | 1,090 | 34 | 4,468 | 1,809 |
| `Lw.Cells` | 975 | 100 | 8,848 | 880 |
| `Lw.Images` | 611 | 99 | 1,517 | 269 |
| `Lw.Images.Reader` | 523 | 83 | 4,709 | 344 |
| `Lw.Heaps` | 430 | 91 | 5,169 | 167 |
| `Lw.Images.Determined` | 389 | 13 | 1,769 | 291 |
| `Lw.Cells.Writer` | 351 | 15 | 7,838 | 207 |
| `Lw.Images.Frames` | 338 | 16 | 1,656 | 241 |
| `Lw.Images.Read_Back` | 164 | 5 | 2,974 | 602 |
| `Lw.Descriptors` | 109 | 10 | 7,513 | 35 |
| `Lw.Images.Round_Trip` | 49 | 6 | 1,354 | 19 |
| `Lw.Records`, `Lw.Octets` | 13 | 15 | 1 | 0.4 |

## Corpus

`cells_round_trip` over the 11,866 files of `corpus/vi`:

| input | images | Ok | heaps | records | fallbacks | tails | tail bytes | deepest |
|---|---|---|---|---|---|---|---|---|
| raw RSRC files | 8,444 | 8,444 | 16,592 | 50,462,643 | 0 | 22 | 30,404,925 | 67 |
| snippet payloads | 807 | 807 | 1,614 | 2,636,545 | 0 | 12 | 2,685,463 | 51 |
| nested `VINS` images | 595 | 595 | 1,186 | 1,985,694 | 0 | 2 | 1,110,948 | 40 |
| deviated variants | 9,251 | 9,251 | 18,206 | 53,099,188 | 0 | 34 | 33,090,388 | 67 |
| `.lvclass` controls | 278 | 278 | 550 | 225,809 | 0 | 0 | 0 | 30 |

Every heap nests (no opaque heap body); the deviated variants store 9,251 header copies, 8,840
pads, 9,251 trailers and 9,103 heap length words. 2,337 files are neither RSRC, snippet nor
class control. The checked build takes about 18 s for all of it.

`cells_bench` over the 8,375 files (266,667,953 bytes; 541,084,809 inflated), release build,
one stage per process, three rounds of two passes, load average 1.1 to 1.4, thread CPU seconds
per pass:

| stage | seconds |
|---|---|
| `INFLATE` | 0.381 to 0.396 |
| `DECODE` | 0.362 to 0.369 |
| `RECORDS` | 0.957 to 0.990 |
| `PARSE` | 1.367 to 1.376 |
| `EMIT` | 0.953 to 0.964 |

One file of the set is shorter than a header and is refused at every stage. `PARSE` is
`DECODE` plus the gate, an emit into `Scratch` and a compare; no file of the set needs the
retry with the per-record gate. Inflation and `PARSE` together, 1.75 to 1.77 s, are 1.8 to
1.9 times the 0.93 to 0.95 s of the Zig library's gated parse of the same files.

## Differences from the Zig cell library

- **The gate.** `Parse` proves `Image_Encodes` of the file from a whole-image emit and
  compare, which costs about one second over the corpus set; the Zig library compares each
  record as it decodes it (about 0.2 s) and states no theorem. The per-record gate here
  decides only which records fall back to opaque cells, and runs only when the whole-image
  compare fails.
- **Speed.** Decoding without a gate costs what the Zig decoder costs; the rest of the gap
  is the gate above and `Emit`'s own work: `Sound` evaluated over every cell (about 0.28 s),
  `Measure` of each section before it is written, and a dispatch on the kind of every cell
  in each of those passes and in `Put`.

- **Container shape.** Sections are one flat list under the image, with the blocks as a
  separate list of counts; the Zig library nests sections under their block. The name order
  lists every section, unnamed ones included; the Zig library lists the named ones.
- **Kind codes.** `Lw.Cells.Kind` and the `Int` lead codes (`U8_Word` 0, `Be16_Word` 1,
  `Be32_Word` 2) differ from the Zig codes, so the two stores are not byte-compatible.
- **Runs.** A run is one span of the store however long; the Zig library chunks runs of more
  than 256 children.
- **Heaps that cannot nest** (a close at depth 0, a close that is not a plain pair, more than
  1,024 open frames) become one opaque body; the Zig library decodes them flat. No corpus heap
  is either.
- **Short typed lists** are not admitted (`Heap_Sound` requires the short flag clear on a
  typed list); the Zig encoder accepts them and its decoder never produces one.
- **An image that cannot be represented** is refused (`Not_Reproduced`); the Zig library keeps
  it as one opaque cell. No corpus image is either.
- **Nested images.** A `VINS` body is an opaque cell; the Zig library builds child image cells.
- **Declared sections, types and link info** are opaque cells here; the Zig library decodes
  them.

Nothing ties the two libraries together beyond each passing its own round trip on the same
files with the same heap tallies.

## A further rung

The heap rung added 870 checks and about 600 prover seconds for 1,650 lines of Ada, of which
the untrusted decoder was 424 checks (largest 695 steps) for a port of about 250 lines of Zig
decoding. The Zig decoders of the next rung (types, declared layouts, link info, records and
their context) are about 1,630 lines, five times the heap decoder, and add the record kinds
`record`, `blob`, `constant`, `zeros`, `count`, `length` and `copy`. By the same basis that is
about 2,500 to 3,500 more checks and 1,200 to 2,000 more prover seconds, a forced run of 15 to
20 minutes at the load above. `count` and `length` fit the run head used for the heap length
word; `copy` refers to another cell and needs a new recursion argument (its source must lie
below the cell), which is the one piece of new proof design.
