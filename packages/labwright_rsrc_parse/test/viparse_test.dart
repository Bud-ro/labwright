import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:labwright_rsrc_parse/testing.dart';
import 'package:test/test.dart';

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
}
