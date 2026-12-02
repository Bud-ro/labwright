import 'dart:typed_data';

import 'package:labwright_rsrc_parse/src/cells/cell_doc.dart';
import 'package:labwright_rsrc_parse/src/cells/cell_versions.dart';
import 'package:test/test.dart';

import 'test_util.dart';

List<int> _labelled() => [
  ...open(0x1234, 1),
  ...bounds(10, 20, 30, 40),
  ...caption('outer'),
  ...open(0x1234, 2),
  ...bounds(1, 2, 3, 4),
  ...caption('inner'),
  ...close(),
  ...close(),
  ...open(0x1234, 3),
  ...bounds(5, 5, 6, 6),
  ...close(),
];

List<int> _referring() => [
  ...open(0x1234, 1),
  ...bounds(10, 20, 30, 40),
  ...caption('outer'),
  ...open(0x1234, 2),
  ...bounds(1, 2, 3, 4),
  ...childRef(1),
  ...close(),
  ...close(),
  ...open(0x1234, 3),
  ...bounds(5, 5, 6, 6),
  ...childRef(2),
  ...close(),
];

Uint8List _file(List<int> heap, {int maxUid = 3}) => buildRsrc([
  (tag: 'MUID', sections: [be32(maxUid)]),
  (tag: 'BDHb', sections: [compressedSection(heapBody(heap))]),
]);

List<(int, int?, int?)> _rows(CellHeap heap) => [
  for (final p in heap.places) (p.object.oid, p.absBounds?.top, p.absBounds?.left),
];

void main() {
  test('a move is a new version whose bounds moved, the inside following, the earlier version untouched', () {
    final versions = CellVersions.parse(_file(_labelled()));
    final before = versions.heap('BDHb');
    versions.moveObject(before.places.first, dx: 100, dy: -5);
    final [outer, inner, last] = versions.heap('BDHb').places;
    final b = outer.object.bounds!;
    expect((b.top, b.left, b.bottom, b.right), (5, 120, 25, 140));
    expect((inner.object.bounds!.top, inner.absBounds!.top, inner.absBounds!.left), (1, 6, 122));
    expect((last.absBounds!.top, last.absBounds!.left), (5, 5));
    expect(_rows(before), [(1, 10, 20), (2, 11, 22), (3, 5, 5)]);
    final again = CellVersions.parse(versions.serialize()).heap('BDHb');
    expect(_rows(again), [(1, 5, 120), (2, 6, 122), (3, 5, 5)]);
    expect(again.places.map((p) => p.object.label), ['outer', 'inner', null]);
  });

  test('a label is written in place of its record, and an object without one refuses a label', () {
    final versions = CellVersions.parse(_file(_labelled()));
    versions.setLabel(versions.heap('BDHb').places[0], 'out');
    versions.setLabel(versions.heap('BDHb').places[1], 'x' * 300);
    final last = versions.heap('BDHb').places[2];
    versions.moveObject(last, dx: 1, dy: 1);
    final again = CellVersions.parse(versions.serialize()).heap('BDHb');
    expect(again.places.map((p) => p.object.label), ['out', 'x' * 300, null]);
    expect(again.places.map((p) => (p.object.oid, p.object.bounds!.top, p.object.bounds!.left)), [
      (1, 10, 20),
      (2, 1, 2),
      (3, 6, 6),
    ]);
    expect(() => versions.setLabel(versions.heap('BDHb').places[2], 'new'), throwsArgumentError);
  });

  test('undo and redo choose a version, and the first version still writes what it wrote', () {
    final versions = CellVersions.parse(_file(_labelled()));
    final inflated = versions.serialize(mode: CellEmitMode.inflated);
    versions.moveObject(versions.heap('BDHb').places[0], dx: 1, dy: 1);
    versions.setLabel(versions.heap('BDHb').places[0], 'outermost');
    final edited = versions.serialize(mode: CellEmitMode.inflated);
    expect(versions.undo(), isTrue);
    expect(versions.heap('BDHb').places[0].object.label, 'outer');
    expect(versions.heap('BDHb').places[0].object.bounds!.top, 11);
    expect(versions.undo(), isTrue);
    expect(versions.undo(), isFalse);
    expect(versions.serialize(mode: CellEmitMode.inflated), inflated);
    expect(versions.redo(), isTrue);
    expect(versions.redo(), isTrue);
    expect(versions.redo(), isFalse);
    expect(versions.serialize(mode: CellEmitMode.inflated), edited);
  });

  test('a clone follows its original with fresh ids, its inner references following', () {
    final versions = CellVersions.parse(_file(_referring()));
    final clone = versions.cloneObject(versions.heap('BDHb').places[0]);
    final heap = versions.heap('BDHb');
    expect(heap.places.map((p) => p.object.oid), [1, 2, 4, 5, 3]);
    expect((clone.object.oid, clone.object.label, clone.object.bounds!.top, clone.parentOid), (4, 'outer', 10, null));
    final inner = heap.childrenOf(clone).single;
    expect((inner.object.oid, inner.parentOid, '${inner.object.refs}'), (5, 4, '[4]'));
    expect(heap.places.last.object.refs, [2]);
    expect(versions.maxUid, 5);
    final again = CellVersions.parse(versions.serialize()).heap('BDHb');
    expect(again.places.map((p) => p.object.oid), [1, 2, 4, 5, 3]);
    expect(versions.undo(), isTrue);
    expect(versions.heap('BDHb').places.map((p) => p.object.oid), [1, 2, 3]);
    expect(versions.maxUid, 3);
  });

  test('a clone whose fresh ids pass 0x8000 widens its headers and references', () {
    final versions = CellVersions.parse(_file(_referring(), maxUid: 0x7ffe));
    final clone = versions.cloneObject(versions.heap('BDHb').places[0]);
    final heap = versions.heap('BDHb');
    expect(heap.places.map((p) => p.object.oid), [1, 2, 0x7fff, 0x8000, 3]);
    final inner = heap.childrenOf(clone).single;
    expect((inner.object.oid, inner.parentOid, '${inner.object.refs}'), (0x8000, 0x7fff, '[${0x7fff}]'));
    final again = CellVersions.parse(versions.serialize()).heap('BDHb');
    expect(again.places.map((p) => p.object.oid), [1, 2, 0x7fff, 0x8000, 3]);
    expect(again.childrenOf(again.byId[0x7fff]!).single.object.refs, [0x7fff]);
  });

  test('a delete takes an object and its inside out, and an edit that does not read back is refused', () {
    final versions = CellVersions.parse(_file(_referring()));
    final first = versions.root;
    final outer = versions.heap('BDHb').places[0];
    expect(
      () => versions.edit(CellProgram()..set([...outer.steps, 0], CellKind.scalar, lead: 0x24, tag: 0x07, a: 0x99)),
      throwsA(isA<CellEditRefused>()),
    );
    expect(versions.root, first);
    versions.deleteObject(outer);
    expect(versions.heap('BDHb').places.map((p) => p.object.oid), [3]);
    final again = CellVersions.parse(versions.serialize()).heap('BDHb');
    expect(again.places.map((p) => '${p.object.oid} ${p.object.refs}'), ['3 [2]']);
  });

  test('a view of an earlier version reads the same through later edits, and compaction keeps the latest', () {
    final versions = CellVersions.parse(_file(_referring()));
    final held = versions.heap('BDHb');
    final seen = [
      for (final p in held.places) '${p.object.oid} ${p.object.label} ${p.object.refs} ${p.absBounds?.top}',
    ];
    for (var k = 0; k < 40; k++) {
      versions.setLabel(versions.heap('BDHb').places[0], 'label $k');
      versions.moveObject(versions.heap('BDHb').places[1], dx: k, dy: 1);
      final clone = versions.cloneObject(versions.heap('BDHb').places[2]);
      versions.deleteObject(clone);
    }
    expect([
      for (final p in held.places) '${p.object.oid} ${p.object.label} ${p.object.refs} ${p.absBounds?.top}',
    ], seen);
    final latest = versions.serialize(mode: CellEmitMode.inflated);
    final compacted = versions.compact();
    expect(compacted.serialize(mode: CellEmitMode.inflated), latest);
    expect(compacted.heap('BDHb').places.first.object.label, 'label 39');
  });

  test('a place held from an earlier version edits nothing once that version is not the current one', () {
    final versions = CellVersions.parse(_file(_referring()));
    final stale = versions.heap('BDHb').places[0];
    versions.deleteObject(stale);
    final root = versions.root, bytes = versions.serialize();
    expect(() => versions.moveObject(stale, dx: 1, dy: 1), throwsStateError);
    expect(() => versions.setLabel(stale, 'x'), throwsStateError);
    expect(() => versions.cloneObject(stale), throwsStateError);
    expect(versions.root, root);
    expect(versions.history, hasLength(2));
    expect(versions.serialize(), bytes);
  });
}
