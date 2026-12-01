import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

const _lv20 = ViVersionWord(major: 20, minor: 0, patch: 0, stage: 0x80, build: 0);

const _lv8 = ViVersionWord(major: 8, minor: 5, patch: 0, stage: 0x80, build: 0);

List<int> _str(String text) => [...be32(text.length), ...text.codeUnits];

/// A LabVIEW 20 variant naming top-level type [topLevel], its value, and named [attributes].
List<int> _variant(int topLevel, List<int> value, [Map<String, List<int>> attributes = const {}]) => [
  0x20, 0x00, 0x80, 0x00, //
  ...be16(topLevel),
  ...value,
  ...be32(attributes.length),
  for (final MapEntry(:key, :value) in attributes.entries) ...[..._str(key), ...value],
];

void main() {
  final pool = ViTypePool(
    poolOf(
      [
        numeric(TypeCode.i32, name: 'n'),
        descriptor(TypeCode.string, [0xff, 0xff, 0xff, 0xff], name: 's'),
        descriptor(TypeCode.cluster, [0, 2, 0, 0, 0, 1], name: 'c'),
        descriptor(TypeCode.array, [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0], name: 'a'),
        descriptor(TypeCode.variant, [], name: 'v'),
        descriptor(TypeCode.boolean, [], name: 'b'),
        descriptor(TypeCode.cluster, [0, 4, 0, 0, 0, 1, 0, 0, 0, 5], name: 'history'),
        descriptor(TypeCode.measureData, [0, 6], name: 't0'),
        descriptor(TypeCode.refnum, [0, 14], name: 'visa'),
        descriptor(TypeCode.path, [0xff, 0xff, 0xff, 0xff], name: 'p'),
      ],
      topLevel: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    ),
  );

  ViDataSpace decode(List<int> flags, List<int> body, {ViVersionWord version = _lv20}) {
    final map = ViTypeMap(u8([...be16(flags.length), 0, 1, for (final f in flags) ...be16(f)])) as ViTypeMapIndexed;
    return ViDataSpace(u8(body), DfdsContext.indexed(pool, map, version));
  }

  test('a data space is a view of its slots, laid out by the context it is given', () {
    final first = decode([0x2000, 0x2000], [...be32(7), ..._str('abc')]);
    expect([for (final slot in first.slots) (slot.entryIndex, slot.offset, slot.length)], [(0, 0, 4), (1, 4, 7)]);
    expect(first.slotAt(1).topLevelIndex, 1);
    expect(first.slotBytes(1), [0, 0, 0, 3, 0x61, 0x62, 0x63]);
    expect(first.serialize(), [...be32(7), ..._str('abc')]);
    expect(() => first.slotAt(2), throwsRangeError);
    final attributed = decode([0, 0, 0, 0, 0x2000], _variant(2, _str('hi'), {'key': _variant(0, [])}));
    expect(attributed.slots.single.length, 6 + 6 + 4 + 7 + 10);
    final ordered = decode([0, 0, 0, 0, 0, 0, 0x0004, 0x2000], [...be32(1), ...List.filled(16, 0)], version: _lv8);
    expect(ordered.slots.single.offset, 4, reason: 'before LabVIEW 10 the operation cluster stores member 2');
    expect(
      () => decode([0x2000], [...be32(1), 0]),
      throwsA(isA<ViFormatException>().having((e) => e.message, 'message', 'default data space: tail at 4')),
    );
  });

  test('the inline map form lays the space out by its own descriptors', () {
    final map =
        ViTypeMap(
              u8([
                0,
                0,
                0,
                2,
                ...descriptor(TypeCode.u16, []),
                ...descriptor(TypeCode.cluster, [0, 2, 0, 0, 0, 0]),
                ...hx('0002 0000 2000 0001 2000'),
              ]),
            )
            as ViTypeMapInline;
    final space = ViDataSpace(u8([1, 2, 3, 4, 5, 6]), DfdsContext.inline(map, _lv8));
    expect([for (final slot in space.slots) (slot.topLevelIndex, slot.offset, slot.length)], [(0, 0, 2), (1, 2, 4)]);
  });

  test('a parsed file gives the data space of a section from its rows, and of other bytes from a parse of them', () {
    final doc = ViDoc.parse(
      buildRsrc([
        (tag: 'vers', sections: [hx('20008000 0000 00 00')]),
        (tag: 'VCTP', sections: [pool.serialize()]),
        (tag: 'TM80', sections: [hx('0002 0001 2000 2000')]),
        (
          tag: 'DFDS',
          sections: [
            [...be32(7), ..._str('abc')],
          ],
        ),
      ]),
    );
    final section = doc.sections.firstWhere((s) => s.tag == 'DFDS');
    final context = dataSpaceContexts(doc.sections)[section.index]!;
    expect(doc.tables.dataSpace.fault, [DataSpaceFault.none.index]);
    final space = ViDataSpace(section.bytes, context);
    expect([for (final slot in space.slots) (slot.entryIndex, slot.offset, slot.length)], [(0, 0, 4), (1, 4, 7)]);
    final edited = ViDataSpace(u8([...be32(7), ..._str('abcd')]), context);
    expect(edited.slots.last.length, 8);
    expect(doc.tables.dataSpace.length, 1);
  });

  test('dataSpaceContexts pairs each DFDS with the TM80 of its index and needs a version word', () {
    final vers = u8([0x20, 0x00, 0x80, 0x00, 0, 0, 3, ...'20.0'.codeUnits.take(3), 0]);
    ViSection section(String tag, int index, Uint8List bytes) => ViSection.loose(tag, bytes, index: index);
    final tm80 = u8(hx('0001 0001 2000'));
    final contexts = dataSpaceContexts([
      section('vers', 0, vers),
      section('VCTP', 0, pool.serialize()),
      section('TM80', 0, tm80),
      section('TM80', 2, tm80),
      section('DFDS', 0, u8([])),
      section('DFDS', 2, u8([])),
      section('DFDS', 5, u8([])),
    ]);
    expect(contexts.keys, [0, 2, 5]);
    expect(contexts[5]!.typeMap, same(contexts[0]!.typeMap));
    expect(
      dataSpaceContexts([section('VCTP', 0, pool.serialize()), section('TM80', 0, tm80), section('DFDS', 0, u8([]))]),
      isEmpty,
    );
    expect(
      dataSpaceContexts([section('vers', 0, vers), section('TM80', 0, tm80), section('DFDS', 0, u8([]))]),
      isEmpty,
    );
  });
}
