import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

Map<String, int> _census(CorpusVi vi) {
  final bytes = vi.bytes;
  final c = <String, int>{};
  void bad(String key) => c[key] = (c[key] ?? 0) + 1;

  final names = readSubViNames(bytes);
  if (names.isNotEmpty) {
    String? self;
    try {
      self = parseVi(bytes).name?.toLowerCase();
    } catch (_) {}
    final seen = <String>{};
    for (final name in names) {
      if (!name.toLowerCase().endsWith('.vi')) bad('subviClean');
      if (name.contains('/') || name.contains(r'\')) bad('subviClean');
      if (!seen.add(name.toLowerCase())) bad('subviClean');
      if (self != null && name.toLowerCase() == self) bad('subviClean');
    }
  }

  final pathNames = <String>{};
  for (final path in readSubViPaths(bytes)) {
    if (path.fileName.isEmpty) bad('subviPathClean');
    if (!pathNames.add(path.fileName.toLowerCase())) bad('subviPathClean');
    if (path.form == ViPathForm.relative && path.segments.isEmpty) bad('subviPathClean');
    if (path.form == ViPathForm.relative && path.upLevels > 20) bad('subviPathClean');
  }

  return c;
}

const subViCensusLaw = CorpusLaw('sub_vi_census', _census);

void subViCensusTests() {
  test('SUBVI: names and paths are clean, deduped and plausible', () async {
    expect(
      await subViCensusLaw.nonzero({'subviClean', 'subviPathClean'}),
      const <String, Map<String, int>>{},
    );
  });
}
