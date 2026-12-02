import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:labwright_rsrc_parse/src/cells/cell_doc.dart';
import 'package:labwright_rsrc_parse/src/cells/object_summary.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

const int _minHeapBody = 6;

final _clock = Stopwatch()..start();
final Map<String, int> _micros = {};

T _lap<T>(String name, T Function() body) {
  final start = _clock.elapsedMicroseconds;
  try {
    return body();
  } finally {
    _micros[name] = (_micros[name] ?? 0) + _clock.elapsedMicroseconds - start;
  }
}

final List<(HeapKind, int)> _heapTags = [
  (HeapKind.blockDiagram, fourCcWord(BlockTag.bdhb.tag)),
  (HeapKind.frontPanel, fourCcWord(BlockTag.fphb.tag)),
];

void _today(ViDoc Function() parse) {
  final doc = _lap('today: ViDoc.parse(heaps)', parse);
  final model = _lap('today: viModelOf', () => viModelOf(doc, subViNames: subViNamesOf(doc.sections)));
  _lap('today: dispose', model.dispose);
}

void _cells(ViDoc Function() parse) {
  final doc = _lap('cells: ViDoc.parse(no heaps)', parse);
  final sections = doc.tables.section, viewed = doc.sections;
  final cells = _lap('cells: lwc_new', CellDoc.empty);
  final refs = <int>[];
  _lap('cells: lwc_add_heap (frame, gate, nest)', () {
    for (final (kind, tag) in _heapTags) {
      for (var row = 0; row < sections.length; row++) {
        if (sections.tag[row] != tag || sections.bodyLen[row] < _minHeapBody) continue;
        refs.addAll([cells.addHeap(viewed[row].bytes), row, kind.index]);
      }
    }
  });
  final tables = _lap(
    'cells: lwc_summarize and table views',
    () => summaryTables(cells.pointer, Uint32List.fromList(refs), doc.tables),
  );
  final model = _lap(
    'cells: viModelOf',
    () => viModelOf(doc, subViNames: subViNamesOf(doc.sections), tables: tables),
  );
  _lap('cells: dispose', () {
    model.dispose();
    cells.dispose();
  });
}

void main(List<String> args) {
  final passes = args.isEmpty ? 1 : int.parse(args.first);
  final loaded = [for (final file in listCorpusVis(corpusVi)) readCorpusVi(file)];
  for (var pass = 0; pass < passes; pass++) {
    _micros.clear();
    for (final bytes in loaded) {
      try {
        _today(() => ViDoc.parse(bytes));
      } on ViFormatException {
        _micros['failures'] = (_micros['failures'] ?? 0) + 1;
      }
      try {
        _cells(() => ViDoc.parse(bytes, heaps: false));
      } on ViFormatException {
        _micros['failures'] = (_micros['failures'] ?? 0) + 1;
      }
    }
    stdout.writeln('pass $pass, ${loaded.length} files, max_rss_mb=${(ProcessInfo.maxRss / 1e6).toStringAsFixed(0)}');
    var today = 0, cells = 0;
    for (final MapEntry(:key, :value) in _micros.entries) {
      stdout.writeln('  ${(value / 1e3).toStringAsFixed(1).padLeft(9)} ms  $key');
      if (key.startsWith('today')) today += value;
      if (key.startsWith('cells')) cells += value;
    }
    stdout.writeln('  today ${(today / 1e3).toStringAsFixed(1)} ms, cells ${(cells / 1e3).toStringAsFixed(1)} ms');
  }
}
