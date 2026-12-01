import 'dart:math';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

const _fuzzIters = 2;

bool _wild(HeapRect r) => [r.left, r.top, r.right, r.bottom].any((c) => c < -200000 || c > 200000);

Map<String, int> _summarize(CorpusVi vi) {
  final bytes = vi.bytes;
  final c = <String, int>{};
  void bad(String key) => c[key] = (c[key] ?? 0) + 1;

  final secs = vi.sections;

  if (secs != null) {
    final lvsr = secs.where((section) => section.tag == 'LVSR').firstOrNull;
    if (lvsr != null && ViSaveRecord(lvsr.stored).versionWord.releaseStage == null) bad('stageUnnamed');
  }

  final m = vi.model;
  if (m == null) return c;

  for (final d in <HeapObjectTree>[...m.blockDiagrams, ...m.frontPanels]) {
    for (final o in d.objects) {
      final r = o.absBounds;
      if (r != null && _wild(r)) bad('wildBounds');
    }
  }

  if (bytes.length >= 64) {
    final rng = Random(0xC0FFEE);
    for (var iter = 0; iter < _fuzzIters && (c['fuzzWild'] ?? 0) == 0; iter++) {
      final mut = Uint8List.fromList(bytes);
      final flips = 1 + rng.nextInt(3);
      for (var k = 0; k < flips; k++) {
        mut[rng.nextInt(mut.length)] ^= 1 << rng.nextInt(8);
      }
      ViModel? built;
      try {
        built = buildViModel(mut);
      } catch (_) {
        built = null;
      }
      if (built == null) continue;
      for (final o in <HeapObjectTree>[...built.blockDiagrams, ...built.frontPanels].expand((d) => d.objects)) {
        final r = o.absBounds;
        if (r != null && _wild(r)) {
          bad('fuzzWild');
          break;
        }
      }
    }
  }

  return c;
}

const invariantsLaw = CorpusLaw('invariants', _summarize);

void invariantsTests() {
  final all = corpusVis.files;
  late final List<Map<String, int>> counts;
  setUpAll(() async => counts = await invariantsLaw.results);

  Map<String, Map<String, int>> violations(Set<String> laws) => perFileNonzero(all, counts, laws);

  test('STRUCTURAL INVARIANT: no decoded object has wild bounds, even under byte-flip fuzzing', () {
    expect(violations({'wildBounds', 'fuzzWild'}), const <String, Map<String, int>>{});
  });

  test('LVSR names a release stage', () {
    expect(violations({'stageUnnamed'}), const <String, Map<String, int>>{});
  });
}
