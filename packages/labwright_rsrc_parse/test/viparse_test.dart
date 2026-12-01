import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:labwright_rsrc_parse/testing.dart';
import 'package:test/test.dart';

import 'test_util.dart';

const _magic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];

void main() {
  test('parses header, block inventory, capability flags, and name; deterministic', () {
    final vi = parseVi(minimalViBytes(blocks: const ['CONP', 'BDHb', 'vers']));
    expect((vi.isVi, vi.creator, vi.formatVersion, vi.name), (true, 'LBVW', 3, 'demo.vi'));
    expect(vi.blocks, ['CONP', 'BDHb', 'vers']);
    expect((vi.hasConnectorPane, vi.hasBlockDiagram, vi.hasFrontPanel, vi.hasSubViLinks), (true, true, false, false));

    final full = minimalViBytes(blocks: const ['FPHb', 'BDHb', 'CONP', 'LIvi'], name: 'top.vi');
    final v2 = parseVi(full);
    expect((v2.hasFrontPanel, v2.hasSubViLinks), (true, true));
    expect(v2.describe(), contains('sub-VI links'));
    expect(parseVi(full).toJson(), parseVi(full).toJson(), reason: 'deterministic for a given input');
  });

  test('rejects non-RSRC and truncated files', () {
    expect(() => parseVi(Uint8List(64)), throwsA(isA<ViFormatException>()));
    expect(() => parseVi(Uint8List.fromList(_magic)), throwsA(isA<ViFormatException>()));
  });

  test('the sub-VI readers list each named IUVI entry of LIbd once, with its path', () {
    List<int> path(List<String> parts) {
      final body = [0, 1, 0, parts.length, for (final part in parts) ...pascal(part)];
      return [...'PTH0'.codeUnits, ...be32(body.length), ...body];
    }

    final diagram = <int>[0, 1, ...'BDHP'.codeUnits];
    final entries = <(List<String>, List<String>?)>[
      (['Lib.lvlib', 'Sub.vi'], ['', 'Sub.vi']),
      (['Instance', '0'], ['0']),
      (['IMAQ Create'], ['<vilib>', 'vision', 'IMAQ Create']),
      (['SUB.VI'], ['', 'other', 'SUB.VI']),
      ([], null),
      (['top.vi'], null),
    ];
    diagram.addAll(be32(entries.length));
    for (final (names, parts) in entries) {
      diagram.addAll([0, 2, ...'IUVI'.codeUnits]);
      while (diagram.length % 4 != 0) {
        diagram.add(0);
      }
      diagram.addAll([...be32(names.length), for (final name in names) ...pascal(name)]);
      if (diagram.length.isOdd) diagram.add(0);
      diagram.addAll(parts == null ? [...'PTH0'.codeUnits, ...be32(0), ...be32(0)] : path(parts));
      diagram.addAll([...be32(0), 0, 0, 0x42, ...be32(0), ...be32(0)]);
      diagram.addAll([...'PTH0'.codeUnits, ...be32(0), ...be32(0), 2, 0x61, 0x62, 0]);
    }
    diagram.addAll([0, 3]);
    final bytes = buildRsrc([
      (
        tag: 'vers',
        sections: [
          [0x20, 0, 0x80, 0],
        ],
      ),
      (tag: 'LIbd', sections: [diagram]),
    ], name: 'top.vi');
    expect(readSubViLinks(bytes).length, entries.length);
    expect(readSubViNames(bytes), ['Sub.vi', 'IMAQ Create', 'top.vi']);
    expect(readSubViPaths(bytes).map((path) => path.text), [r'Sub.vi', r'<vilib>\vision\IMAQ Create']);
    expect(readSubViNames(Uint8List(8)), isEmpty);
    expect(readSubViPaths(Uint8List(8)), isEmpty);
  });
}
