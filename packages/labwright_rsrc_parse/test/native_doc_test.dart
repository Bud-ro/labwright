import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

Uint8List _heapFile(int objects) {
  final body = heapBody([
    for (var oid = 1; oid <= objects; oid++) ...[...open(0x2f, oid), ...caption('object $oid'), ...close()],
  ]);
  return buildRsrc([
    (
      tag: 'BDHb',
      sections: [body, compressedSection(body)],
    ),
    (
      tag: 'vers',
      sections: [
        [1, 2],
      ],
    ),
  ]);
}

void main() {
  test('a column, an arena and an emitted file stay readable after their document is dropped', () {
    const objects = 40, documents = 3000, garbageBytes = 1 << 16;
    final file = _heapFile(objects);
    final columns = <TypedData>[], emitted = <Uint8List>[];
    for (var i = 0; i < documents; i++) {
      final doc = ViDoc.parse(file), tables = doc.tables;
      columns.add([tables.object.oid, tables.strings, tables.inflated][i % 3]);
      if (i % 100 == 0) emitted.add(doc.emit());
      Uint8List(garbageBytes);
    }
    final want = ViDoc.parse(file).tables;
    expect(want.object.length, 2 * objects);
    expect(want.inflated, isNotEmpty);
    for (var i = 0; i < documents; i++) {
      expect(columns[i], [want.object.oid, want.strings, want.inflated][i % 3]);
    }
    for (final bytes in emitted) {
      expect(bytes, file);
    }
  });

  test('a document without a section owns nothing and parses nothing', () {
    for (var i = 0; i < 1000; i++) {
      final tables = ViDoc.ofSections(const []).tables;
      expect(tables.section.length + tables.object.length + tables.strings.length, 0);
    }
  });
}
