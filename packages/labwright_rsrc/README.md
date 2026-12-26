# labwright_rsrc

Dart bindings for the [native RSRC parser](../../native/rsrc/README.md). The code is mostly generated, going directly into `lib/src/tables.g.dart`. This requires Zig 0.17.1 in order to build.

```dart
final doc = LwDocument.parse(File('example.vi').readAsBytesSync());
final sections = doc.sections;
for (var i = 0; i < sections.length; i++) {
  final tag = String.fromCharCodes([for (var shift = 24; shift >= 0; shift -= 8) sections.tag(i) >> shift & 0xff]);
  print('$tag ${sections.id(i)} "${doc.text(sections.name(i))}"');
}
final objects = doc.objects;
for (var i = 0; i < objects.length; i++) {
  print('${objects.heap(i).name} object ${objects.oid(i)}: ${objects.role(i).name}');
}
doc.dispose();
```

## Test and measure

```sh
dart test -x corpus
LABWRIGHT_CORPUS=/path/to/corpus dart test -t corpus   # default: corpus/ at the repository root
dart run tool/bench.dart [touch|handles]
```
