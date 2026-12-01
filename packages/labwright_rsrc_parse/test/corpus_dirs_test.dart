@Tags(['corpus'])
library;

import 'package:test/test.dart';

import '../tool/doc_digest.dart';
import 'corpus_dirs.dart';

void main() {
  final all = corpusVis.files;

  test('corpusVis yields each VI exactly once (no symlink duplicates)', () {
    final canonical = <String>{};
    final duplicates = <String>[
      for (final f in all)
        if (!canonical.add(f.resolveSymbolicLinksSync())) f.path,
    ];
    expect(duplicates, isEmpty, reason: 'symlink-duplicated corpus entries: ${duplicates.take(5).toList()}');
    expect(canonical.length, all.length);
  });

  test('the columns a document binds digest to what the native laws pin', () {
    const stride = 61;
    final containers = listCorpusVis(corpusVi, libraries: true);
    final pinned = docDigestsFile().readAsLinesSync();
    expect(pinned, hasLength(containers.length));
    for (var i = 0; i < containers.length; i += stride) {
      expect(digestOfVi(readCorpusVi(containers[i])), pinned[i], reason: containers[i].path);
    }
  });
}
