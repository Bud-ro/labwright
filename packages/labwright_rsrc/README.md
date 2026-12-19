# labwright_rsrc

Dart bindings for the [native RSRC parser](../../native/rsrc/README.md). The code is mostly generated, going directly into `lib/src/tables.g.dart`. This requires Zig 0.17.1 in order to build.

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

## Test and measure

```sh
dart test -x corpus
LABWRIGHT_CORPUS=/path/to/corpus dart test -t corpus   # default: corpus/ at the repository root
dart run tool/bench.dart [touch|handles]
```
