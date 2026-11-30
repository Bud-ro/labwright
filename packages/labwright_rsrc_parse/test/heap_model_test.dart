import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

List<int> c4(int op, List<int> payload) => [0xc4, op, payload.length, ...payload];

List<int> pth0(String path) => [...'PTH0'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 1, ...pascal(path)];

void main() {
  test('HeapRect is a value: equal edges are one map key, any differing edge is another', () {
    const rect = HeapRect(top: 1, left: 2, bottom: 3, right: 4);
    final decoded = HeapRect.fromPayload(hx('0001 0002 0003 0004'))!;
    expect(decoded, rect, reason: 'a rebuilt rect equals the one it was decoded from');
    expect(decoded.hashCode, rect.hashCode);
    expect(decoded.toPayload(), hx('0001 0002 0003 0004'));
    expect(HeapRect.fromPayload(hx('0001 0002 0003')), isNull);
    const others = <HeapRect>[
      HeapRect(top: 9, left: 2, bottom: 3, right: 4),
      HeapRect(top: 1, left: 9, bottom: 3, right: 4),
      HeapRect(top: 1, left: 2, bottom: 9, right: 4),
      HeapRect(top: 1, left: 2, bottom: 3, right: 9),
    ];
    expect({rect, decoded, ...others}.length, 5);
  });

  group('model aggregation', () {
    test('buildViModelFromDecoded aggregates version, components and records', () {
      final vers = [...pascal('10.0'), 0x00, ...'VIDS'.codeUnits, ...pascal('My Example.vi')];
      final table = [...pascal('Sine'), ...pascal('Square'), ...pascal('Ramp')];
      final bd = [0xc4, 0x2e, table.length, ...table, ...hx('c4 2d 08 0000 0000 0000 0000')];
      final m = buildViModelFromDecoded([dsec(vers, tag: 'vers'), dsec(bd, comp: true)]);
      expect((m.version, m.title), ('10.0', 'My Example.vi'));
      expect(m.components.any((c) => c.tag == 'BDEx'), isTrue);
    });

    test('the JSON export lists Call Library entry points and library paths once each', () {
      List<int> cln(int oid) => [
        ...open(BdObjectClass.callLibrary.code, oid),
        ...c4(0xc4, 'ps5000RunStreaming'.codeUnits),
        ...c4(0xa4, pth0('ps5000.dll')),
        ...close(),
      ];
      final json = viModelToJson(
        buildViModelFromDecoded([
          dsec(heapBody([...cln(1), ...cln(2)]), tag: 'BDHb'),
        ]),
      );
      expect(json['symbolNames'], ['ps5000RunStreaming']);
      expect(json['libraryPaths'], ['ps5000.dll']);
    });
  });

  group('meta', () {
    test('versionFromSections decodes version + VIDS title; null when absent', () {
      final bytes = [0xAB, ...pascal('10.0'), 0x00, ...'VIDS'.codeUnits, ...pascal('My Example.vi')];
      final info = versionFromSections([sec('vers', bytes)]);
      expect((info.version, info.title), ('10.0', 'My Example.vi'));
      expect(versionFromSections([sec('vers', pascal('not a version'))]).version, isNull);
    });

    test('componentsFromDecoded summarizes per-block sizes, largest first', () {
      ViSection d(String tag, int rawLen, int decLen, bool comp) =>
          ViSection.loose(tag, Uint8List(decLen), stored: Uint8List(rawLen), compressed: comp);
      final comps = componentsFromDecoded([
        d('FPHb', 100, 100, false),
        d('BDEx', 50, 5000, true),
        d('BDEx', 20, 200, true),
      ]);
      expect(comps.first.tag, 'BDEx');
      final bd = comps.firstWhere((c) => c.tag == 'BDEx');
      expect((bd.sectionCount, bd.decompressedBytes, bd.rawBytes, bd.compressed), (2, 5200, 70, true));
      expect(comps.firstWhere((c) => c.tag == 'FPHb').compressed, isFalse);
    });
  });

  test('objects whose ids lie far apart are found by id without a slot per id between them', () {
    const far = 0xfffffffe;
    final body = heapBody([
      ...open(0x2f, 3),
      ...close(),
      ...[0x10, 0x19, 0x02, 0xfe, 0x00, 0x0a, 0xfd, 0x80, 0x00, ...be32(far)],
      ...close(),
    ]);
    final diagram = buildBlockDiagram(body);
    expect(diagram.objects.map((object) => object.oid), [3, far]);
    expect(diagram.byId[far], same(diagram.objects[1]));
    expect(diagram.byId[3], same(diagram.objects[0]));
    expect(diagram.byId[4], isNull);
    final twice = heapBody([
      ...[0x10, 0x19, 0x02, 0xfe, 0x00, 0x0a, 0xfd, 0x80, 0x00, ...be32(far)],
      ...close(),
      ...[0x10, 0x19, 0x02, 0xfe, 0x00, 0x0a, 0xfd, 0x80, 0x00, ...be32(far)],
      ...close(),
    ]);
    expect(() => buildBlockDiagram(twice), throwsA(isA<ViFormatException>()));
  });

  test('model builders are total over arbitrary bytes', () {
    expectTotal(8, 2000, 200, (b) {
      decodeVersion(b);
      blockComponents(b);
    });
    expectTotal(3, 1500, 160, (b) {
      final m = buildViModel(b);
      expect(m, isA<ViModel>());
    });
    for (final (seed, step) in const [(7, 0xc4), (13, 0x19), (11, 0x22)]) {
      final junk = [for (var i = 0; i < 400; i++) (i * seed + step) & 0xff];
      buildViModelFromDecoded([dsec(junk)]);
    }
  });
}
