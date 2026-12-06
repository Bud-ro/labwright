# labwright_rsrc

Dart binding for the native library in `native/rsrc`, which reads, understands and writes LabVIEW
RSRC files. A document is an immutable set of tables of fixed-size rows over one byte pool; this
package exposes them as typed-data views of the native memory, with no copying and no per-row
allocation.

```dart
final doc = RsrcDocument.parse(bytes);
final objects = doc.objects;
for (var i = 0; i < objects.length; i++) {
  print('${objects.oid(i)} ${doc.text(objects.label(i))}');
}
final o = objects[0];
print('${o.role.name} ${o.parentRow?.oid} ${o.labelText}');
doc.dispose();
```

- `RsrcDocument.parse`, `open` (a nested file), `emit`, `find`, `bytes` (a view into the pool),
  `text` (an ASCII text as it is, any other as its row of `utf8Texts`: the native library reads it in the
  code page the summary names, so the binding holds no code-page decoder), `dispose` (a `NativeFinalizer` releases a
  document that is never disposed).
- `edit()` begins an edit: `addBytes`, `replace` with an `Lw…Builder` of rows, `commit` returns
  `LwCommitted` or `LwRefused` with the rule broken.
- `share()` hands a document to another isolate, which takes it with `RsrcDocument.receive`.
- `LwCatalogue` holds the tables read without a file.
- `lwDescribeTable` gives a table's description at run time: its row type, layer, and each
  field's name, doc, offset, size, `LwFieldType` and the table it refers to.

Each table is an `Lw…Rows` class with one method per field taking the row number, and an
`Lw…` extension type for a row. Every enumeration of the C header is a Dart `enum`, or an extension
type of bits for flags. All of it is in `lib/src/tables.g.dart`, generated from `lw_describe` and
`LW_T_ENUM` by `dart run tool/gen_tables.dart`; `test/generated_test.dart` fails when it differs.

## Build

The build hook runs `zig build -Doptimize=ReleaseFast -Dverify-decode=false -Dtarget=…` for the
hook's target in `native/rsrc/zig` and bundles the shared library. It needs Zig 0.17.1 alone (the
`zig` user-define, else `ZIG`, else `zig` on `PATH`): the build compiles libdeflate from source.

## Test and measure

```sh
dart test -x corpus
LABWRIGHT_CORPUS=/path/to/corpus dart test -t corpus   # default: corpus/ at the repository root
dart run tool/bench.dart [touch|handles]
```
