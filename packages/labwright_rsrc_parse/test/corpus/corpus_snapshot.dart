import 'dart:convert';

import 'package:test/test.dart';

import '../corpus_dirs.dart';

// TODO: the LabVIEW 7.0 save parses into a document and then fails to build a model.
const kModelBuildFailures = {'vi-corpus/sources/jdnichollsc__Automated-classrooms/LABORATORIOS.vi'};

/// Whether the model failed to build, then its front-panel and block-diagram object counts.
List<Object?> _summarizeVi(CorpusVi vi) {
  final m = vi.model;
  if (m == null) return [true, 0, 0];
  return [
    false,
    m.frontPanels.fold<int>(0, (a, b) => a + b.objects.length),
    m.blockDiagrams.fold<int>(0, (a, b) => a + b.objects.length),
  ];
}

const corpusSnapshotLaw = CorpusLaw('corpus_snapshot', _summarizeVi);

void corpusSnapshotTests() {
  test('every model holds the front-panel and block-diagram objects the native snapshot counts', () async {
    final rows = await corpusSnapshotLaw.results;
    final byName = {
      for (final (i, file) in corpusVis.files.indexed) corpusRelativePath(file.path): rows[i],
    };
    final snapshot = jsonDecode(corpusSnapshotFile().readAsStringSync()) as Map<String, dynamic>;
    final diffs = <String>[];
    for (final group in (snapshot['groups'] as List).cast<Map<String, dynamic>>()) {
      for (final file in (group['files'] as List).cast<Map<String, dynamic>>()) {
        final name = file['name'] as String;
        final row = byName[name];
        if (row == null) continue;
        final [failed as bool, fp as int, bd as int] = row;
        if (failed != kModelBuildFailures.contains(name)) {
          diffs.add('$name: the model ${failed ? 'fails to build' : 'builds'}');
        } else if (!failed && (fp != file['fp'] || bd != file['bd'])) {
          diffs.add('$name: front-panel ${file['fp']} -> $fp, block-diagram ${file['bd']} -> $bd');
        }
      }
    }
    for (final refusal in (snapshot['errors'] as List).cast<Map<String, dynamic>>()) {
      if (byName[refusal['name']] case [false, _, _]) diffs.add('${refusal['name']}: the model builds');
    }
    expect(diffs, isEmpty, reason: diffs.take(20).join('\n'));
  });
}
