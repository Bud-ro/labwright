# labwright_rsrc_parse

A clean-room reader for the LabVIEW™ software RSRC container (`.vi` / `.ctl` / `.llb`).
Info about the format can be viewed here: https://labviewwiki.org/wiki/Resource_Container.

This is a LabVIEW-specific RSRC parser. The container descends from the classic Mac resource
fork, but its header, descriptors and name table differ, and only the block types LabVIEW
writes are modelled; there is no guarantee that any other RSRC-tagged file reads.

Every block type LabVIEW writes is catalogued in `BlockTag`. A block that is only a layout is
declared once, in `tool/block_schema.dart`: its fields in order, each a word, a run of bytes or
words, a Pascal string or a range declared undecoded. `tool/gen_block_docs.dart` turns the
declaration into the Dart view and its byte diagram (`lib/src/generated/block_views.dart`), the
field docs (`lib/src/generated/block_docs.dart`) and the layout the native decoder reads
(`native/zig/src/block_layouts.zig`). A parse gives every section a row of `block_decode`: the
layout its tag declares, whether the fields tile the body and where they stop if not. A
declaration can also say that a field holds one value (`equals:`), repeats an earlier field
(`repeats:`) or is the product of earlier ones (`product:`), that bytes are constant (`Const`),
that a run of records ends at the one whose field holds a four-character code (`Extent.until`)
or a member of a catalogue (`Extent.untilMember`),
that a length word states the bytes after it to the end of its record (`spansRest:`),
that bytes run to the end a length field states from the start of its record (`Extent.sized`),
that a word is a multiple of a unit (`multipleOf:`),
and that a form applies when the body holds a signature at an offset (`SignatureAt`); `MNGI` and
`DSIM` are declared that way, each PNG or MNG chunk a record, and so are the `PTH0` path of `HLPP`
and `DLLP` and the records of a `WEMF` metafile. A block whose Dart view is hand-written (`handView:`) generates its layout alone:
`ViPath` in `lib/src/pth0.dart` reads the components of bytes `lw_check_block` has held to the
declaration, without building a document, so a path embedded in another block costs one call.
The link info of `LIvi`, `LIbd`, `LIfp` and `LIds` is a grammar, not a layout: entries carry no
length and their shape follows their four-character kind (the `LinkKind` catalogue) and the
saving version. `native/zig/src/links.zig` walks it during a parse into a row of `link_info` per
section (which of the three places of the first entry walked, how far the walk went, and where
the bytes that are not decoded start) and a row of `link_entry` per walked entry (its extent,
kind, and where the qualified name and the path of what it links lie). `ViLinkInfo` reads the
rows. A `VINS` block is declared as its two forms, the directory of 256-byte name slots
(`PStr(slot:)`) and a whole VI file; `native/zig/src/instances.zig` pairs each file with its slot
in a row of `instance`, and the caller parses the stored bytes of the section. `VICD` declares
its header; the `CODE` chunk is at an offset the header's layout word and architecture select,
in one of four forms declared as records that belong to no field (`located` in the schema), and
`native/zig/src/compiled_code.zig` locates it into a row of `compiled_code` and a row of
`code_symbol` per name. What takes more than a layout is
hand-written beside it: `native/zig/src/images.zig` verifies the CRC-32 of every chunk and
inflates the image data of each embedded image and the compressed ancillary chunks, and
`lw_account_image` counts the bytes of a picture body that are modelled and the ones copied. The
streams of one body inflate to at most `LW_MAX_PICTURE_INFLATED_BYTES` together; at a stream that
does not inflate within what is left of that the count stops with the fault `contentLimit`, and
`lw_account` counts the section as faulted.
`lw_account` (`native/zig/src/accounting.zig`) counts a whole file from the rows of a parse, one
count per `AccountKey`: the container's parts, then for every payload the bytes a decoder accounts
for, of a heap the records graded `semantic` or `valueKindKnown`; the file of an instance in
`VINS` is counted by its own parts. `attributeVi`, `tool/coverage.dart` and the inspector's
coverage view read those counts. The
blocks that take more than a layout live in `lib/src/blocks/<TAG>_<name>.dart` as views over
the section bytes with their byte layout at the top of the file. The end goal is a decoder for
_every_ resource type.

## Native parser

The container, the sections, inflation, the heap walk, the type descriptors, the type maps, the
default data space and the declared blocks are a Zig library in `native/zig`;
`hook/build.dart` builds it with `zig build` (Zig 0.17.1 as `zig` on `PATH`) and the Dart side
binds it over FFI. `dart run`, `dart test`, `dart build` and `flutter` run the hook; `dart compile
exe` does not bundle the library. The hook reads the user-defines of this package from the
`pubspec.yaml` of the workspace or app being built; it sees no environment variable but `PATH`
and the few others the hook runner lets through.

```yaml
hooks:
  user_defines:
    labwright_rsrc_parse:
      optimize: ReleaseSafe             # the Zig optimize mode, ReleaseFast unless set
      zig: /opt/zig/zig                 # the Zig executable, `zig` unless set
      codec: libdeflate                 # what inflates: zlib, libdeflate or zig (see below)
      implementation: build/other/lib   # a directory holding another build of the library
```

`implementation` skips Zig altogether and bundles the `liblabwright_rsrc.so` (or `.dylib`, or
`labwright_rsrc.dll`) found in that directory, so any implementation of the C ABI can be run
through the same binding, tests and benchmarks. A relative path counts from that `pubspec.yaml`. `zig build test` runs the library's own tests, `zig build wasm`
builds it for `wasm32-freestanding`, and `zig build bench -- <directory> [passes]` times it
over a directory of VIs. `zig build fuzz -- <directory> [rounds] [seed] [stride]` parses, walks,
inflates, decodes the types of and re-emits mutations of every VI in a `ReleaseSafe` build, where an out-of-bounds
index or an overflow stops the run with the file and round it happened on. Each round also lays
a data space and a bare tag value out by a random lattice of types that share members.

What inflates is a build option, `zig build -Dcodec=zlib|libdeflate|zig`, and the `codec`
user-define of the hook. `zlib` links the system zlib (`-lz`; the zlib development package must
be installed) and inflates each stream with one `inflate(Z_FINISH)` into its exactly-sized
output, one `z_stream` per parse; `libdeflate` links the system libdeflate (`-ldeflate`); `zig`
is the decoder of this library, `native/zig/src/raw_inflate.zig`, and links nothing. Unset, the
codec is `zlib` where the library is built for the machine that builds it, other than Windows,
and `zig` everywhere else: `wasm32-freestanding`, Android and every other cross target have no
system zlib to link, so `zig build wasm` and `zig build lib -Dtarget=aarch64-linux-android`
inflate with the Zig decoder. A codec named explicitly is linked whatever the target. The hook
builds for the host by its native target at the baseline CPU (`-Dcpu=baseline`) so that the
system library is found; that library then links the C library of the host. The linked library
verifies the Adler-32 of a stream; with `zig` the library computes it. Emit compresses with
`std.compress.flate` under every codec.

The codecs agree on every stream of the corpus. On damaged streams zlib 1.3 and the Zig decoder
have not been seen to differ, in what they inflate or in how many bytes they read; `zig build
fuzz` stops if they do. libdeflate 1.19 inflates four kinds of stream the other two refuse, and
the fuzzer counts them (`streams_only_codec_opened`): a codeword that an incomplete code of one
codeword leaves unused, a literal/length symbol 286 or 287 of a fixed block, a distance symbol
30 or 31 of a fixed block, and a match in a block whose distance code is empty. A test in
`native/zig/src/tests.zig` pins each codec on a stream of each kind.

`native/labwright_rsrc.h` is the whole contract, generated from `tool/doc_schema.dart`: a few
entry points, no callbacks and no state between calls. A parse returns one block, a single
allocation that holds a copy of the file, the inflated sections and every table, and `lw_free`
releases it; the block is never written after the parse returns. On the Dart side every column
is a view of that block, which is released once no view of it is reachable. `ViDoc.dispose()`
and `ViModel.dispose()` release it at once instead, after which the document, its model and
every list read from either must not be touched. A model edits copies: `DocTables.fork()` gives
it tables of its own and a table is copied into Dart memory (`detach()`) before its first write.

A parse lists every section a descriptor of the info area places inside the file, in block
order and descriptor order within a block. A row of `section` holds the descriptor's section
id, its name offset and the span of the name it selects in the name table, the word of the
descriptor that is not yet decoded, and the stored and inflated payloads; `ViSection` reads it.
An edit rebinds the `secRel` of every descriptor whose section moved, and is refused when a
section moves and the descriptors do not run back to back from the block list to the name
table.

A parse fills the `span` table only when asked (`LW_PARSE_SPANS`, `ViDoc.parse(bytes, spans:
true)`): one row per framed record of each heap with the family it belongs to, its id among
that family, the object it lies in, the value it decodes to and the tier it is decoded to; the
text of the records that carry one is in `span_text`, and the heap's row says where the framing
stopped and the bytes graded `semantic` and `valueKindKnown`. A row is 22 bytes and the rows
outnumber the objects about nine to one, so a parse that does not ask for them pays nothing.
`HeapSpans` reads the rows of one heap, each as a `HeapSpanInfo` with the names the catalogues
give it.
A parse decodes the type descriptors of every `VCTP` section: a row of `type_pool` per section, a row
of `type` per descriptor with the word and the ranges of `type_word` and `type_text` its body
grammar gives, and after the rows an index names, a row per inline base of a typedef. A pool that
does not decode keeps its row, which names the fault and where it lies, and has no other rows.
`lw_parse_types` decodes a run of descriptors that is not a section of a file, in the inline
grammar of LabVIEW 8.5 and older too. `ViTypePool`, `ViTypeRun` and `ViType` read the rows; the
bytes between a decoded body and its label are `ViType.undecoded`.
`lw_encode_type` writes the descriptor of a code with an encoder and `lw_edit_types` appends or
replaces a descriptor of a pool or rewrites its top-level list; the `encode` builders of the
`ViType` classes and `ViModel.addType`, `replaceType` and `setTopLevelTypes` call them.
A parse decodes every `TM80` section into a row of `type_map` with its entries in
`type_map_entry`, and every `DTHP` section into a row of `type_heap`. The inline forms of
LabVIEW 8.5 and older hold their descriptors in the section: those are a further row of
`type_pool` each, after the rows of the `VCTP` sections, which the row of the map or the heap
table names. A body that does not decode keeps its row with the fault and where it lies.
`ViTypeMap` and `ViDataTypeHeap` read the rows, of a parsed section (`ofSection`) or of bytes
given alone.
Every `DFDS` section is laid out too: a row of `data_space` names the map, the pool and
the version word it was laid out by, and `data_space_slot` has a row per stored value. The
values of a variant saved before LabVIEW 8.6 are walked through the descriptors the variant
carries, which leave no rows. The values of one parse are walked within an allowance of
`LW_VALUE_STEPS_PER_BYTE` visits per byte of the file and its inflated payloads, which a pool
whose clusters share members cannot outgrow; a data space past it has the fault `work`.
Every stage draws what it reads from one meter on the builder (`builder.Draw`): stored
envelopes and library members from the length of the file; heap bodies, type bodies, data-space
slots, block bodies and link-info bodies each from the length of the file and its inflated payloads; value
visits from that length times the allowance. Sections that share bytes are read no further.
`ViDataSpace` reads the rows when it is given the bytes of the
parsed section and the context `dataSpaceContexts` made for it, and parses a body given with
any other context as loose sections. The map flags and the measurement flavours are catalogues.
The heap, attribute, class, block-tag, type-code, refnum-kind, measurement-flavour and map-flag catalogues in `lib/src/generated/catalogue.dart` and
`native/zig/src/catalogue.zig` are generated from `tool/catalogue_schema.dart` by the same
`tool/gen_doc_tables.dart`.

The library's corpus laws run in Zig: `zig build laws -- <corpus directory> [law]` parses every
VI, snippet, library (`.llb`) and palette menu (`.mnu`) under the directory once, across the machine's cores, and holds each to the laws
in `native/zig/src/laws`, printing the first violations with their file, law, expected and
actual values, then the CPU seconds each law took. Six files under `test/` pin what the laws
compare against, and `--update` rewrites them: `doc_digests.txt` has one line per corpus file, in
the order of `listCorpusVis` with its libraries, with a 64-bit FNV-1a digest of every column and arena the C ABI
exposes for a parse with spans, or `refused`; `corpus_snapshot.json` groups the VIs by block set with their heap object
counts; `block_fields.txt` has one line per integer field of the declared layouts, with how many
values the corpus holds of it and their sum as the declaration reads them, so a field read in
another width or byte order changes its line; `image_accounting.txt` has the corpus totals of the
`images` law, the chunks, verified checksums and modelled, copied, compressed and inflated bytes
of every `MNGI` and `DSIM` section; `accounting.txt` has the corpus totals of `lw_account`, where
every byte of a file goes and how much of its payloads a decoder accounts for, then one line per
block tag with its sections, bytes, decoded bytes and sections whose decoder faults;
`law_violations.txt` lists the violations a law is
known to count, and the declared layouts no corpus section has. `--counts` prints
every count of every VI. `dart run tool/doc_digest.dart --columns <file>` prints one digest per
column of a single VI through the Dart binding, and the corpus suite checks a sample of the
digest file the same way, so the columns Dart binds are the ones the laws read. The Dart tests
otherwise cover the binding and the layers above the library.

The harness is compiled optimised with safety checks, which takes far longer than the run it
buys. While a law is being written, `zig build laws -Dlaws-optimize=debug -- <corpus directory>
<law>` compiles in about a second and runs several times slower, which is the shorter loop; the
default mode is the one CI holds the corpus to.
`zig build laws-exe -Dlaws-optimize=debug --watch -fincremental` keeps `zig-out/bin/lw-laws`
rebuilt as the sources are saved, in about a tenth of a second per change on x86-64 Linux, where
the debug mode compiles without LLVM; the harness is then run by hand as `zig-out/bin/lw-laws
../../test <corpus directory> <law>`.

## Trademarks

LabVIEW™ is a trademark of National Instruments. Neither Labwright, nor any software programs
or other goods or services offered by Labwright, are affiliated with, endorsed by, or sponsored
by National Instruments. This package is a clean-room reader for the RSRC container format and
is not an NI product.

## License
BSD-3-Clause
