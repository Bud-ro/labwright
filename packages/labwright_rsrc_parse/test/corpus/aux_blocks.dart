import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

const _probes = <String, List<(String, bool Function(Uint8List))>>{
  'VICD': [('VICD', _vicd)],
};

bool _vicd(Uint8List b) => ViCompiledCode(b).codeSize >= 0;

Map<String, int> _undecoded(CorpusVi vi) {
  final c = <String, int>{};
  final sections = vi.decoded;
  if (sections == null) return c;
  for (final section in sections) {
    for (final (key, probe) in _probes[section.tag] ?? const <(String, bool Function(Uint8List))>[]) {
      if (!probe(section.bytes)) c[key] = (c[key] ?? 0) + 1;
    }
  }
  return c;
}

const kUndecodedAuxSections = <String, Map<String, int>>{};

const auxBlocksLaw = CorpusLaw('aux_blocks', _undecoded);

void auxBlocksTests() {
  test('every aux block instance decodes', () async {
    final keys = {
      for (final probes in _probes.values)
        for (final (key, _) in probes) key,
    };
    expect(await auxBlocksLaw.nonzero(keys), kUndecodedAuxSections);
  });
}
