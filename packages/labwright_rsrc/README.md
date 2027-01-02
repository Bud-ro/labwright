# labwright_rsrc

Dart bindings for the [native RSRC parser](../../native/rsrc/README.md). The code is mostly generated, going directly into `lib/src/tables.g.dart`. This requires Zig 0.17.1 in order to build.

```dart
final file = LwDocument.parse(File('example.vi').readAsBytesSync());
final doc = file.doc;
print('${doc.kind.name} ${doc.vi?.name}, saved by ${doc.vi?.version?.major}.${doc.vi?.version?.minor}');
for (final r in doc.undecoded) {
  print('not decoded: ${ascii.decode(r.tag)} ${r.id} "${r.name}"');
}
if (doc.vi?.blockDiagram case final diagram?) {
  for (final p in diagram.paint) {
    print('${p.object.class$.name} ${p.object.oid} at ${p.object.area.left}, ${p.object.area.top}');
  }
}
file.release();
```

## Test and measure

```sh
dart test -x corpus
LABWRIGHT_CORPUS=/path/to/corpus dart test -t corpus   # default: corpus/ at the repository root
dart run tool/bench.dart [parse]
```
