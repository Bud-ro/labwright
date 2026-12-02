import 'dart:convert';
import 'dart:io';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';
import 'model_json.dart';

final RegExp _index = RegExp(r'\[\d+\]');

void _diff(Object? a, Object? b, String path, Set<String> into) {
  if (a is Map && b is Map) {
    for (final key in {...a.keys, ...b.keys}) {
      _diff(a[key], b[key], '$path.$key', into);
    }
    return;
  }
  if (a is List && b is List && a.length == b.length) {
    for (var i = 0; i < a.length; i++) {
      _diff(a[i], b[i], '$path[$i]', into);
    }
    return;
  }
  if (a is List && b is List) {
    into.add('${path.replaceAll(_index, '[]')} (length ${a.length} vs ${b.length})');
    return;
  }
  if (a != b) into.add(path.replaceAll(_index, '[]'));
}

void main(List<String> args) {
  final builder = ViModelBuilder.values.byName(args.isEmpty ? ViModelBuilder.cellHeaps.name : args.first);
  final files = listCorpusVis(corpusVi);
  var identical = 0, differing = 0, bothFail = 0;
  final classes = <String, int>{}, examples = <String, String>{};
  for (final file in files) {
    final bytes = readCorpusVi(file);
    final today = modelJsonOf(bytes, ViModelBuilder.tables), cells = modelJsonOf(bytes, builder);
    if (today == cells) {
      if (today.startsWith('error')) bothFail++;
      identical++;
      continue;
    }
    differing++;
    final found = <String>{};
    if (today.startsWith('error') || cells.startsWith('error')) {
      found.add('build: $today vs $cells');
    } else {
      _diff(jsonDecode(today), jsonDecode(cells), '', found);
    }
    for (final what in found) {
      classes[what] = (classes[what] ?? 0) + 1;
      examples[what] ??= file.path.substring(corpusVi.path.length + 1);
    }
  }
  stdout.writeln(
    'builder=${builder.name} files=${files.length} identical=$identical differing=$differing both_fail=$bothFail',
  );
  for (final MapEntry(:key, :value) in classes.entries.toList()..sort((a, b) => b.value.compareTo(a.value))) {
    stdout.writeln('  $value files: $key (e.g. ${examples[key]})');
  }
}
