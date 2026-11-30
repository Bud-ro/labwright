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

  test('a disposed document is released once and refuses to emit', () {
    final doc = ViDoc.parse(_heapFile(4));
    expect(doc.isDisposed, isFalse);
    doc.dispose();
    doc.dispose();
    expect(doc.isDisposed, isTrue);
    expect(doc.emit, throwsStateError);
  });

  test('a model writes into tables of its own and leaves the document as parsed', () {
    final body = heapBody([
      ...open(0x2f, 1),
      ...bounds(10, 20, 110, 220),
      ...open(0x0a, 2),
      ...bounds(3, 4, 13, 44),
      ...caption('named'),
      ...close(),
      ...close(),
    ]);
    final doc = ViDoc.parse(
      buildRsrc([
        (tag: 'BDHb', sections: [body]),
      ]),
    );
    Map<String, List<num>> columns() {
      final copies = <String, List<num>>{};
      visitColumns(doc.tables, (name, column) => copies[name] = List.of(column as List<num>));
      return copies;
    }

    final parsed = columns();
    final model = viModelOf(doc), diagram = model.blockDiagrams.single;
    final labelled = diagram.byId[2]!;
    expect(labelled.absBounds, const HeapRect(top: 13, left: 24, bottom: 23, right: 64));
    expect(doc.tables.objectBounds.absBoundsTop, [10, 13]);
    model.moveObject(diagram, labelled, dx: 5, dy: 7);
    model.setLabel(diagram, labelled, 'renamed twice');
    labelled.typeDescIdx = 3;
    expect(labelled.absBounds, const HeapRect(top: 20, left: 29, bottom: 30, right: 69));
    expect(labelled.labelLength, 3 + 'renamed twice'.length);
    expect(columns(), parsed);
    expect(
      viModelOf(doc).blockDiagrams.single.byId[2]!.absBounds,
      const HeapRect(top: 13, left: 24, bottom: 23, right: 64),
    );
  });

  test('a hand-built object holds what it is given and nothing else', () {
    final object = BdObject(oid: 7, kind: BdObjectClass.constant.code, offset: 4);
    expect([
      object.bounds,
      object.absBounds,
      object.boundsOffset,
      object.parentOid,
      object.bgRgb,
      object.label,
    ], everyElement(isNull));
    expect(object.constant, isNotNull);
    object
      ..absBounds = const HeapRect(top: 1, left: 2, bottom: 3, right: 4)
      ..parentOid = 9
      ..structRgb = 0x102030
      ..termCount = 2
      ..addRef(HeapRefKind.childRef, 5)
      ..addRef(HeapRefKind.childRef, 6);
    expect(object.hasAbsBounds, isTrue);
    expect(object.bounds, isNull);
    expect(object.parentOid, 9);
    expect(object.structRgb, 0x102030);
    expect(object.refs, [5, 6]);
    expect(object.firstRefOf(HeapRefKind.childRef), 5);
    object.bounds = const HeapRect(top: 5, left: 6, bottom: 7, right: 8);
    expect(object.bounds, const HeapRect(top: 5, left: 6, bottom: 7, right: 8));
    expect(object.absBounds, const HeapRect(top: 1, left: 2, bottom: 3, right: 4));
  });

  test('a document without a section owns nothing and parses nothing', () {
    for (var i = 0; i < 1000; i++) {
      final tables = ViDoc.ofSections(const []).tables;
      expect(tables.section.length + tables.object.length + tables.strings.length, 0);
    }
  });
}
