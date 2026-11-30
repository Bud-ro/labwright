# labwright_rsrc_parse

A clean-room reader for the LabVIEW™ software RSRC container (`.vi` / `.ctl` / `.llb`).
Info about the format can be viewed here: https://labviewwiki.org/wiki/Resource_Container.

This is a LabVIEW-specific RSRC parser. The container descends from the classic Mac resource
fork, but its header, descriptors and name table differ, and only the block types LabVIEW
writes are modelled; there is no guarantee that any other RSRC-tagged file reads.

Every block type LabVIEW writes is catalogued in `BlockTag`; each decoded one lives in
`lib/src/blocks/<TAG>_<name>.dart` as a view over the section bytes with its byte layout at
the top of the file. The end goal is a decoder for _every_ resource type.

## Native parser

The container, the sections, inflation and the heap walk are a Zig library in `native/zig`;
`hook/build.dart` builds it with `zig build` (Zig 0.17.1 as `zig` on `PATH`) and the Dart side
binds it over FFI. `dart run`, `dart test`, `dart build` and `flutter` run the hook; `dart compile
exe` does not bundle the library. The optimize mode is the `optimize` user-define of the hook
(`ReleaseFast` unless set). `zig build test` runs the library's own tests, `zig build wasm`
builds it for `wasm32-freestanding`, and `zig build bench -- <directory> [passes]` times it
over a directory of VIs. `zig build fuzz -- <directory> [rounds] [seed] [stride]` parses, walks,
inflates and re-emits mutations of every VI in a `ReleaseSafe` build, where an out-of-bounds
index or an overflow stops the run with the file and round it happened on.

`native/labwright_rsrc.h` is the whole contract, generated from `tool/doc_schema.dart`: a few
entry points, no callbacks and no state between calls. A parse returns one block, a single
allocation that holds a copy of the file, the inflated sections and every table, and `lw_free`
releases it; the block is never written after the parse returns. On the Dart side every column
is a view of that block, which is released once no view of it is reachable. `ViDoc.dispose()`
and `ViModel.dispose()` release it at once instead, after which the document, its model and
every list read from either must not be touched. A model edits copies: `DocTables.fork()` gives
it tables of its own and a table is copied into Dart memory (`detach()`) before its first write.

`test/doc_digests.txt` pins what the library produces: one line per corpus VI, in the order of
`listCorpusVis`, with a 64-bit FNV-1a digest of every column and arena the C ABI exposes, or
`refused`. The corpus suite checks it, so any implementation of `native/labwright_rsrc.h` can be
held to it. `dart run tool/doc_digest.dart` rewrites the file and `dart run tool/doc_digest.dart
--columns <file>` prints one digest per column of a single VI.

## Trademarks

LabVIEW™ is a trademark of National Instruments. Neither Labwright, nor any software programs
or other goods or services offered by Labwright, are affiliated with, endorsed by, or sponsored
by National Instruments. This package is a clean-room reader for the RSRC container format and
is not an NI product.

## License
BSD-3-Clause
