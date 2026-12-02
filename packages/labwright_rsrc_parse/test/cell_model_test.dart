import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

List<int> _heap() => [
  ...open(0x1234, 1),
  ...bounds(10, 20, 30, 40),
  ...caption('outer'),
  ...open(0x1234, 2),
  ...bounds(1, 2, 3, 4),
  ...close(),
  ...close(),
];

ViModel _cellModel() {
  final was = viModelBuilder;
  viModelBuilder = ViModelBuilder.cellHeaps;
  try {
    return buildViModel(
      buildRsrc([
        (tag: 'MUID', sections: [be32(2)]),
        (tag: 'BDHb', sections: [compressedSection(heapBody(_heap()))]),
      ]),
    );
  } finally {
    viModelBuilder = was;
  }
}

void main() {
  test('a model built from cells holds no byte offsets, so an edit through one throws and writes nothing', () {
    final model = _cellModel();
    addTearDown(model.dispose);
    final diagram = model.blockDiagrams.single;
    final [outer, inner] = diagram.objects;
    expect((outer.bounds?.top, outer.label, inner.absBounds?.left), (10, 'outer', 22));
    expect((outer.boundsOffset, outer.labelOffset), (null, null));
    expect(() => outer.offset, throwsRangeError);
    expect(() => outer.end, throwsRangeError);
    final before = model.serialize();
    expect(() => model.moveObject(diagram, outer, dx: 1, dy: 1), throwsArgumentError);
    expect(() => model.setLabel(diagram, outer, 'renamed'), throwsArgumentError);
    expect(model.serialize(), before);
  });
}
