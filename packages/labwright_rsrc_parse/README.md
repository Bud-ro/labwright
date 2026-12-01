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

The container, the sections and the heap walk are a SPARK library in `native/spark`, which
inflates and deflates through the system zlib, or through libdeflate when asked; `hook/build.dart` builds it with `gprbuild`
(found on `PATH`, else through `alr exec`, with the GNAT 16.1.0 and GPRbuild 26.0.1 pinned in
`native/spark/alire.toml`) and the Dart side binds it over FFI. `dart run`, `dart test`,
`dart build` and `flutter` run the hook; `dart compile exe` does not bundle the library. The
hook builds for the host only, and reads the user-defines of this package from the
`pubspec.yaml` of the workspace or app being built; it sees no environment variable but `PATH`
and the few others the hook runner lets through.

```yaml
hooks:
  user_defines:
    labwright_rsrc_parse:
      optimize: checked                 # `release` unless set; `checked` keeps the run-time checks
      codec: libdeflate                 # `zlib` unless set; `libdeflate` links the system libdeflate instead
      implementation: build/other/lib   # a directory holding another build of the library
```

`implementation` skips the build altogether and bundles the `liblabwright_rsrc.so` (or
`.dylib`, or `labwright_rsrc.dll`) found in that directory, so any implementation of the C ABI
can be run through the same binding, tests and benchmarks; `tool/diff_native.dart` compares two
such directories over the corpus and its mutations. A relative path counts from that
`pubspec.yaml`. `native/spark/README.md` gives the proof command (`./prove.sh`), the library's
own tests, fuzzer, digest checker and bench, and what the proof assumes of the C around it.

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

`test/doc_digests.txt` pins what the library produces: one line per corpus VI, snippet, library
(`.llb`) and palette menu (`.mnu`), in the order of `listCorpusVis` with its libraries, with a
64-bit FNV-1a digest of every column and arena the C ABI exposes, or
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
