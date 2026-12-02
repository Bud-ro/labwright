import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

Uint8List _pool(List<Uint8List> descriptors, {List<int> topLevel = const []}) =>
    poolOf([for (final d in descriptors) d], topLevel: topLevel);

void main() {
  test('the builders give the bytes of the native encoder, which refuses what a code cannot take', () {
    expect(ViBooleanType.encode(label: 'ab'), [0, 8, 0x40, TypeCode.boolean, 2, 0x61, 0x62, 0]);
    expect(ViEnumType.encode(TypeCode.enumU8, ['ab'], property: 3), [
      0,
      11,
      0,
      TypeCode.enumU8,
      0,
      1,
      2,
      0x61,
      0x62,
      0,
      3,
    ]);
    expect(ViArrayType.encode(1, dimSizes: [kViUnboundedLength, 3]), hx('0010 0040 0002 ffffffff 00000003 0001'));
    expect(ViFunctionType.encode([3, 4], trailer: [9], flags: 0x80), hx('000b 80f0 0002 0003 0004 09'));
    expect(ViStringType.encode(code: TypeCode.cString), [0, 4, 0, TypeCode.cString]);
    expect(() => ViNumericType.encode(TypeCode.refnum), throwsA(isA<ViFormatException>()));
    expect(() => ViClusterType.encode(List.filled(40000, 0)), throwsA(isA<ViFormatException>()));
  });

  test('a model adds, replaces and re-lists top-level types, reloading what depends on them', () {
    final file = buildRsrc([
      (
        tag: 'VCTP',
        sections: [
          _pool(
            [
              ViNumericType.encode(TypeCode.i32, label: 'n'),
              ViFunctionType.encode([0]),
            ],
            topLevel: [1],
          ),
        ],
      ),
      (tag: 'CONP', sections: [be16(1)]),
      (tag: 'MUID', sections: [be32(1)]),
    ]);
    final model = buildViModel(file);
    expect(model.types.map((t) => t.kind), [ViDataType.i32, ViDataType.function]);
    expect((model.connectorPaneType as ViFunctionType).parameterCount, 1);

    final text = model.addType(ViStringType.encode(label: 'text'));
    expect((text, model.types.length, model.types[2].label), (2, 3, 'text'));
    model.replaceType(1, ViFunctionType.encode([0, text]));
    expect((model.connectorPaneType as ViFunctionType).parameterCount, 2);
    expect(model.types[2].label, 'text');

    final pane = model.addType(ViFunctionType.encode([text]));
    model.setTopLevelTypes([pane, 0]);
    expect(ViTypePool(model.section('VCTP')!.bytes).topLevelIndices, [pane, 0]);
    expect((model.connectorPaneType as ViFunctionType).parameterIndexAt(0), text);

    expect(() => model.replaceType(9, ViVoidType.encode()), throwsA(isA<ViFormatException>()));
    expect(() => model.addType(Uint8List(3)), throwsA(isA<ViFormatException>()));
    expect(model.types, hasLength(4));

    final again = buildViModel(model.serialize());
    expect(again.types.map((t) => t.label), ['n', null, 'text', null]);
    expect(again.types.map((t) => t.kind), [
      ViDataType.i32,
      ViDataType.function,
      ViDataType.string,
      ViDataType.function,
    ]);
    expect((again.connectorPaneType as ViFunctionType).parameterIndexAt(0), text);
  }, skip: onTodaysBuilderOnly([CellBuilderLacks.typePoolEdits]));
}
