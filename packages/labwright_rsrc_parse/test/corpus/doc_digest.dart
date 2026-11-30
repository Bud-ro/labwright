import 'package:test/test.dart';

import '../../tool/doc_digest.dart';
import '../corpus_dirs.dart';

String _digest(CorpusVi vi) => digestOfVi(vi.bytes);

const docDigestLaw = CorpusLaw('doc_digest', _digest);

const docDigestRegenCommand = 'dart run packages/labwright_rsrc_parse/tool/doc_digest.dart';

void docDigestTests() {
  test('every VI parses into the document tables its digest pins', () async {
    final want = docDigestsFile().readAsLinesSync();
    final have = await docDigestLaw.results;
    final files = corpusVis.files;
    final diffs = [
      if (want.length != have.length) 'the digest file names ${want.length} VIs, the corpus has ${have.length}',
      for (var i = 0; i < have.length && i < want.length; i++)
        if (have[i] != want[i]) '${corpusRelativePath(files[i].path)}: ${want[i]} -> ${have[i]}',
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
