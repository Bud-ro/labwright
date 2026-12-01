import 'package:test/test.dart';

import '../../tool/doc_digest.dart';
import '../corpus_dirs.dart';

String _digest(CorpusVi vi) => digestOfVi(vi.bytes);

const docDigestLaw = CorpusLaw('doc_digest', _digest);

const docDigestRegenCommand = 'dart run packages/labwright_rsrc_parse/tool/doc_digest.dart';

void docDigestTests() {
  test('every VI, library and menu parses into the document tables its digest pins', () async {
    final want = docDigestsFile().readAsLinesSync();
    final containers = listCorpusVis(corpusViDir, libraries: true);
    final have = await docDigestLaw.results;
    final files = corpusVis.files;
    final digestOf = {for (var i = 0; i < files.length; i++) files[i].path: have[i]};
    String digestAt(int i) => digestOf[containers[i].path] ?? digestOfVi(readCorpusVi(containers[i]));
    final diffs = [
      if (want.length != containers.length)
        'the digest file names ${want.length} containers, the corpus has ${containers.length}',
      for (var i = 0; i < containers.length && i < want.length; i++)
        if (digestAt(i) != want[i]) '${corpusRelativePath(containers[i].path)}: ${want[i]} -> ${digestAt(i)}',
    ];
    expect(
      diffs,
      isEmpty,
      reason:
          'the document tables diverged from their digests (${diffs.length} file(s)):\n'
          '${diffs.take(20).join('\n')}\n'
          'If intended, regenerate and commit the diff: $docDigestRegenCommand',
    );
  });
}
