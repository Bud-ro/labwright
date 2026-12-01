import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

void main() {
  test('clusters index their members; fields resolve against the pool', () {
    final pool = ViTypePool(
      poolOf([
        descriptor(TypeCode.boolean, []),
        numeric(TypeCode.i32, name: 'handle'),
        descriptor(TypeCode.cluster, [0, 2, 0, 0, 0, 1], name: 'pair'),
      ]),
    );
    final cluster = pool[2] as ViClusterType;
    expect((cluster.memberCount, cluster.label), (2, 'pair'));
    expect(cluster.memberIndices, [0, 1]);
    final fields = clusterFields(cluster, pool.types);
    expect(fields.map((f) => f.kind), [ViDataType.boolean, ViDataType.i32]);
    expect(fields[1].label, 'handle');
    expect(clusterFields(pool[0], pool.types), isEmpty);
    expect(namedTypes(pool.types).map((t) => t.label), ['handle', 'pair']);
  });

  test('a pool reads the rows of its section, or decodes loose bytes, and throws the fault of one that does not', () {
    final bytes = poolOf(
      [
        descriptor(TypeCode.enumU16, [0, 2, 6, ...'Rising'.codeUnits, 7, ...'Falling'.codeUnits, 0, 0], name: 'Edge'),
        descriptor(TypeCode.refnum, [0, 1, 0, 1, 0, 0]),
        descriptor(TypeCode.function, [0, 1, 0, 0, 9, 9]),
      ],
      topLevel: [2, 0],
    );
    final section = ViSection.loose('VCTP', bytes);
    for (final pool in [ViTypePool(bytes), ViTypePool.ofSection(section)]) {
      final edge = pool[0] as ViEnumType;
      expect(edge.items, ['Rising', 'Falling']);
      expect((edge.label, edge.property, edge.kind), ('Edge', 0, ViDataType.enumU16));
      final log = pool[1] as ViRefnumType;
      expect((log.refnumKind, log.clientCount, log.clientIndexAt(0)), (ViRefnumKind.dataLog, 1, 0));
      expect((pool[2] as ViFunctionType).undecoded, [9, 9]);
      expect(pool.topLevelIndices, [2, 0]);
      expect(pool.descriptorsEnd, bytes.length - 6);
      expect(pool.serialize(), bytes);
    }
    expect(section.doc.tables.typePool.length, 1);
    expect(typePoolFrames(bytes), isTrue);
    expect(typePoolFrames(Uint8List.sublistView(bytes, 0, bytes.length - 1)), isFalse);
    expect(
      () => ViTypePool(
        poolOf([
          descriptor(TypeCode.cluster, [3, 0xe7]),
        ]),
      ),
      throwsA(isA<ViFormatException>().having((e) => e.message, 'message', 'type descriptors: body at 8')),
    );
  });

  test('arrays: dimension sizes and the element index; typeLabel spells array<element>', () {
    final oneD = ViTypePool(
      poolOf([
        numeric(TypeCode.dbl),
        descriptor(TypeCode.array, [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0]),
      ]),
    );
    final a = oneD[1] as ViArrayType;
    expect((a.dimCount, a.dimSizeAt(0), a.elementIndex), (1, 0xffffffff, 0));
    expect(typeLabel(a, oneD.types), 'array<dbl>');
    expect(typeLabel(oneD[0], oneD.types), 'dbl');
    final twoD = ViTypePool(
      poolOf([
        numeric(TypeCode.dbl),
        descriptor(TypeCode.array, [0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0], name: 'grid'),
      ]),
    );
    final g = twoD[1] as ViArrayType;
    expect((g.dimCount, g.dimSizeAt(1), g.elementIndex, g.label), (2, 4, 0, 'grid'));
  });

  test('typedefs: id, path components and the inline base to the end; the base carries the label', () {
    List<int> base(List<int> d) => [...d]..[1] += 4;
    final pool = ViTypePool(
      poolOf([
        descriptor(TypeCode.boolean, []),
        numeric(TypeCode.i32),
        descriptor(TypeCode.typeDef, [
          0, 0, 0, 7, 0, 0, 0, 2, //
          ...'Lib'.codeUnits, ...'Y.ctl'.codeUnits,
          ...base(descriptor(TypeCode.cluster, [0, 2, 0, 0, 0, 1], name: 'Pair')),
        ]),
      ]),
    );
    final t = pool[2] as ViTypedefType;
    expect((t.id, t.componentCount, t.componentAt(1), t.hasLabel, t.label), (7, 2, 'Y.ctl', false, 'Pair'));
    final b = t.base as ViClusterType;
    expect(b.memberIndices, [0, 1]);
    expect(b.declaredLength - b.length, 4);
    expect(clusterFields(b, pool.types).map((f) => f.kind), [ViDataType.boolean, ViDataType.i32]);
    expect(serializedDefaultSize(t, pool.types), 5);
  });

  test('serializedDefaultSize: fixed-width leaves, cluster is the member sum, variable/unknown are null', () {
    final pool = ViTypePool(
      poolOf([
        descriptor(TypeCode.voidType, []),
        numeric(TypeCode.i8),
        numeric(TypeCode.i16),
        numeric(TypeCode.i32),
        numeric(TypeCode.i64),
        numeric(TypeCode.dbl),
        numeric(TypeCode.ext),
        numeric(TypeCode.complexExt),
        descriptor(TypeCode.enumU8, [0, 0, 0]),
        descriptor(TypeCode.enumU16, [0, 0, 0]),
        descriptor(TypeCode.enumU32, [0, 0, 0]),
        descriptor(TypeCode.boolean, []),
        descriptor(TypeCode.refnum, [0, 8]),
        descriptor(TypeCode.string, [0xff, 0xff, 0xff, 0xff]),
        descriptor(TypeCode.array, [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 3]),
        descriptor(TypeCode.variant, []),
        descriptor(TypeCode.ptr, []),
        descriptor(TypeCode.cluster, [0, 3, 0, 11, 0, 3, 0, 5]),
        descriptor(TypeCode.cluster, [0, 1, 0, 13]),
      ]),
    );
    int? sz(int i) => serializedDefaultSize(pool[i], pool.types);
    expect([for (var i = 0; i < 13; i++) sz(i)], [0, 1, 2, 4, 8, 8, 16, 32, 1, 2, 4, 1, 4]);
    expect([for (var i = 13; i < 17; i++) sz(i)], [null, null, null, null]);
    expect((sz(17), sz(18)), (13, null));
  });

  test('typeKindHistogram counts kinds, most-frequent first', () {
    final pool = ViTypePool(
      poolOf([
        descriptor(TypeCode.cluster, [0, 0]),
        descriptor(TypeCode.cluster, [0, 0]),
        descriptor(TypeCode.string, [0xff, 0xff, 0xff, 0xff]),
        descriptor(TypeCode.cluster, [0, 0]),
        descriptor(TypeCode.boolean, []),
      ]),
    );
    final h = typeKindHistogram(pool.types);
    expect((h['cluster'], h['string'], h['boolean'], h.keys.first), (3, 1, 1, 'cluster'));
  });

  test('a type map is a view of its row: flags by entry, the inline types, or the fault it names', () {
    final indexed = ViTypeMap(hx('0003 0004 8000d000 2000 8000d001')) as ViTypeMapIndexed;
    expect((indexed.count, indexed.indexShift), (3, 4));
    expect([for (var i = 0; i < 3; i++) indexed.flagsAt(i)], [0xd000, 0x2000, 0xd001]);
    expect(indexed.serialize(), hx('0003 0004 8000d000 2000 8000d001'));
    expect(() => indexed.flagsAt(3), throwsRangeError);
    final inline =
        ViTypeMap(
              u8([
                0,
                0,
                0,
                2,
                ...descriptor(TypeCode.boolean, [], name: 'Boolean'),
                ...descriptor(TypeCode.u32, [], name: 'flg'),
                ...hx('0003 0000 1000 0001 2000 0001 80080000'),
              ]),
            )
            as ViTypeMapInline;
    expect(inline.types.map((t) => t.label), ['Boolean', 'flg']);
    expect(
      [for (var i = 0; i < inline.count; i++) (inline.typeIndexAt(i), inline.flagsAt(i))],
      [
        (0, 0x1000),
        (1, 0x2000),
        (1, 0x80000),
      ],
    );
    expect(
      () => ViTypeMap(hx('0003 0004 8000')),
      throwsA(isA<ViFormatException>().having((e) => e.message, 'message', 'type map: word at 4')),
    );
  });

  test('a data-type heap table is a view of its row: the form, its words, the inline types and entries', () {
    final compact = ViDataTypeHeap(hx('00170004')) as ViDataTypeHeapCompact;
    expect((compact.heapTypeCount, compact.firstTopLevelIndex, compact.viTypeIndexBase), (0x17, 4, 2));
    expect((ViDataTypeHeap(hx('1234')) as ViDataTypeHeapWord).word, 0x1234);
    final inline =
        ViDataTypeHeap(
              u8([0, 0, 0, 1, ...descriptor(TypeCode.boolean, [], name: 'Auto Stop'), ...hx('0002 0000 0000')]),
            )
            as ViDataTypeHeapInline;
    expect(inline.types.single.label, 'Auto Stop');
    expect([for (var i = 0; i < inline.count; i++) inline.typeIndexAt(i)], [0, 0]);
    expect(
      ViDataTypeHeap(u8([0, 0, 0, 1, ...descriptor(TypeCode.boolean, [])])),
      isA<ViDataTypeHeapRetained>(),
    );
    expect(
      () => ViDataTypeHeap(hx('00')),
      throwsA(isA<ViFormatException>().having((e) => e.message, 'message', 'data-type heap table: truncated at 1')),
    );
  });

  test('a parsed file gives the map and heap table of a section from its rows', () {
    final doc = ViDoc.parse(
      buildRsrc([
        (tag: 'TM80', sections: [hx('0001 0001 2000')]),
        (tag: 'DTHP', sections: [hx('0003 0002')]),
      ]),
    );
    final map = ViTypeMap.ofSection(doc.sections.firstWhere((s) => s.tag == 'TM80')) as ViTypeMapIndexed;
    final heap = ViDataTypeHeap.ofSection(doc.sections.firstWhere((s) => s.tag == 'DTHP')) as ViDataTypeHeapCompact;
    expect((map.count, map.indexShift, map.flagsAt(0), heap.heapTypeCount, heap.viTypeIndexBase), (1, 1, 0x2000, 3, 0));
    expect((doc.tables.typeMap.length, doc.tables.typeHeap.length), (1, 1));
  });
}
