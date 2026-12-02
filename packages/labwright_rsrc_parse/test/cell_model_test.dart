import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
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
  (
    tag: 'VCTP',
    sections: [
      poolOf([ViNumericType.encode(TypeCode.i32, label: 'n')], topLevel: [0]),
    ],
  ),
  (tag: 'BDHb', sections: [compressedSection(heapBody(heap))]),
]);

ViModel _cellModel(Uint8List file) {
  final was = viModelBuilder;
  viModelBuilder = ViModelBuilder.cellHeaps;
  try {
    final model = buildViModel(file);
    addTearDown(model.dispose);
    return model;
  } finally {
    viModelBuilder = was;
  }
}

BdDiagram _reread(ViModel model) => _cellModel(model.serialize()).blockDiagrams.single;

Uint8List _rewritten(Uint8List file) {
  final versions = CellVersions.parse(file);
  try {
    return versions.serialize();
  } finally {
    versions.dispose();
  }
}

int _maxUid(ViModel model) => ViMaxUid(_cellModel(model.serialize()).section(BlockTag.muid.tag)!.bytes).maxUid;

void main() {
  test('a model built from cells holds no byte offsets', () {
    final [outer, inner, _] = _cellModel(_file(_labelled())).blockDiagrams.single.objects;
    expect((outer.bounds?.top, outer.label, inner.absBounds?.left), (10, 'outer', 22));
    expect((outer.boundsOffset, outer.labelOffset, outer.hasLabelRecord), (null, null, true));
    expect(() => outer.offset, throwsRangeError);
    expect(() => outer.end, throwsRangeError);
  });

  test('a move is a cell edit, and the model and the file it writes both follow it', () {
    final model = _cellModel(_file(_labelled()));
    final diagram = model.blockDiagrams.single;
    final [outer, inner, last] = diagram.objects;
    model.moveObject(diagram, outer, dx: 100, dy: -5);
    expect((outer.bounds!.top, outer.bounds!.left, outer.bounds!.bottom, outer.bounds!.right), (5, 120, 25, 140));
    expect((inner.bounds!.top, inner.absBounds!.top, inner.absBounds!.left), (1, 6, 122));
    expect((last.absBounds!.top, last.absBounds!.left), (5, 5));
    final again = _reread(model);
    expect(again.objects.map((o) => (o.oid, o.absBounds!.top, o.absBounds!.left)), [
      (1, 5, 120),
      (2, 6, 122),
      (3, 5, 5),
    ]);
    expect(again.objects.map((o) => o.label), ['outer', 'inner', null]);
  });

  test('a label is a cell edit of its record, and an object without one refuses a label', () {
    final model = _cellModel(_file(_labelled()));
    final diagram = model.blockDiagrams.single;
    final [outer, inner, last] = diagram.objects;
    model.setLabel(diagram, outer, 'out');
    model.setLabel(diagram, inner, 'x' * 300);
    expect((outer.label, inner.label, inner.labelLength), ('out', 'x' * 300, 305));
    model.moveObject(diagram, last, dx: 1, dy: 1);
    final again = _reread(model);
    expect(again.objects.map((o) => o.label), ['out', 'x' * 300, null]);
    expect(again.objects.map((o) => (o.oid, o.bounds!.top, o.bounds!.left)), [(1, 10, 20), (2, 1, 2), (3, 6, 6)]);
    expect(() => model.setLabel(diagram, last, 'new'), throwsArgumentError);
  });

  test('a transaction is one version, undo takes it back whole, and a type edit is refused on cells', () {
    final file = _file(_referring());
    final model = _cellModel(file);
    var diagram = model.blockDiagrams.single;
    model.moveObject(diagram, diagram.objects[0], dx: 1, dy: 1);
    model.setLabel(diagram, diagram.objects[0], 'outermost');
    model.transact(() {
      model.allocateUid();
      model.allocateUid();
    });
    expect(_maxUid(model), 5);
    expect(() => model.addType(ViBooleanType.encode(label: 'b')), throwsUnsupportedError);
    expect(model.undo(), isTrue);
    expect(_maxUid(model), 3);
    expect(model.undo(), isTrue);
    diagram = model.blockDiagrams.single;
    expect((diagram.objects[0].label, diagram.objects[0].bounds!.top), ('outer', 11));
    expect(model.undo(), isTrue);
    expect(model.blockDiagrams.single.objects[0].bounds!.top, 10);
    expect(model.undo(), isFalse);
    expect(model.serialize(), _rewritten(file));
  });

  test('a clone follows its original with fresh ids and references, and undo takes it out', () {
    final file = _file(_referring());
    final model = _cellModel(file);
    final (heap: diagram, :clone) = model.cloneObject(
      model.blockDiagrams.single,
      model.blockDiagrams.single.objects[0],
    );
    expect(identical(diagram, model.blockDiagrams.single), isTrue);
    expect(diagram.objects.map((o) => o.oid), [1, 2, 4, 5, 3]);
    expect((clone.oid, clone.label, clone.bounds!.top, clone.parentOid), (4, 'outer', 10, null));
    final inner = diagram.childrenOf(clone).single;
    expect((inner.oid, inner.parentOid, '${inner.refs}'), (5, 4, '[4]'));
    expect(diagram.objects.last.refs, [2]);
    expect(_maxUid(model), 5);
    expect(_reread(model).objects.map((o) => o.oid), [1, 2, 4, 5, 3]);
    expect(model.undo(), isTrue);
    expect(model.blockDiagrams.single.objects.map((o) => o.oid), [1, 2, 3]);
    expect(model.serialize(), _rewritten(file));
  });

  test('a clone whose fresh ids pass 0x8000 widens its headers and references', () {
    final model = _cellModel(_file(_referring(), maxUid: 0x7ffe));
    final (heap: diagram, :clone) = model.cloneObject(
      model.blockDiagrams.single,
      model.blockDiagrams.single.objects[0],
    );
    expect(diagram.objects.map((o) => o.oid), [1, 2, 0x7fff, 0x8000, 3]);
    final inner = diagram.childrenOf(clone).single;
    expect((inner.oid, inner.parentOid, '${inner.refs}'), (0x8000, 0x7fff, '[${0x7fff}]'));
    final again = _reread(model);
    expect(again.objects.map((o) => o.oid), [1, 2, 0x7fff, 0x8000, 3]);
    expect(again.childrenOf(again.byId[0x7fff]!).single.refs, [0x7fff]);
  });

  test('a byte edit of a section and an edit on cells are never both taken: the second is refused', () {
    final bytesFirst = _cellModel(_file(_labelled()));
    bytesFirst.section(BlockTag.muid.tag)!.edit((bytes) => ViMaxUid(bytes).maxUid = 9);
    final diagram = bytesFirst.blockDiagrams.single;
    expect(
      () => bytesFirst.moveObject(diagram, diagram.objects.first, dx: 1, dy: 1),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('MUID'))),
    );
    expect(_maxUid(bytesFirst), 9);
    final cellsFirst = _cellModel(_file(_labelled()));
    final moved = cellsFirst.blockDiagrams.single;
    cellsFirst.moveObject(moved, moved.objects.first, dx: 1, dy: 1);
    expect(
      () => cellsFirst.section(BlockTag.muid.tag)!.edit((bytes) => ViMaxUid(bytes).maxUid = 9),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('MUID'))),
    );
    expect((_maxUid(cellsFirst), _reread(cellsFirst).objects.first.bounds!.top), (3, 11));
  });
}
