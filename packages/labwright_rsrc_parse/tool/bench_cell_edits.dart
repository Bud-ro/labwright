import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/src/cells/cell_versions.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

enum _Op { move, relabel, clone, delete }

enum _Measure { edit, refresh, built, written }

const int _defaultEdits = 10000;
const int _defaultSampleEdits = 100;
const int _maxShift = 7;
const String _mark = '+';
const int _heldSample = 64;
const int _fullCheckEvery = 1000;
const List<int> _percentiles = [50, 90, 99, 100];
const int _percent = 100;
const int _cellBytes = 12;
const int _budgetBytes = 16 * 1024;
const int _refreshBudgetMicros = 1000;
const String _sampleFlag = '--sample=';
const String _editsFlag = '--edits=';
const int _seed = 5;

final Stopwatch _clock = Stopwatch()..start();

double _micros(int ticks) => ticks * Duration.microsecondsPerSecond / _clock.frequency;

final class _Totals {
  final Map<_Op, Map<_Measure, List<double>>> samples = {
    for (final op in _Op.values) op: {for (final m in _Measure.values) m: <double>[]},
  };
  final Map<_Op, int> refused = {for (final op in _Op.values) op: 0};
  int files = 0, heldChecks = 0, heldFailures = 0, roundTripFailures = 0;
}

String _describe(CellPlace p) =>
    '${p.object.oid} ${p.object.classCode} ${p.object.label} ${p.object.refs} ${p.object.bounds} ${p.absBounds}';

CellPlace _at(CellHeap heap, List<int> chain) => chain.fold(heap.top, (p, k) => p.child(k));

void _run(Uint8List bytes, int edits, _Totals totals, {required bool largestOnly}) {
  final CellVersions versions;
  try {
    versions = CellVersions.parse(bytes);
  } on Object {
    return;
  }
  final first = versions.heaps;
  if (first.isEmpty) return;
  var chosen = [for (var h = 0; h < first.length; h++) h];
  if (largestOnly) {
    var best = 0;
    for (var h = 1; h < first.length; h++) {
      if (first[h].places.length > first[best].places.length) best = h;
    }
    chosen = [best];
  }
  final held = [for (final h in chosen) ...first[h].places];
  if (held.isEmpty) return;
  final seen = [for (final p in held) _describe(p)];
  final targets = <(int, List<int>)>[], withBounds = <int>[], withLabel = <int>[];
  for (final h in chosen) {
    for (final p in first[h].places) {
      if (p.object.bounds != null) withBounds.add(targets.length);
      if (p.object.hasLabel) withLabel.add(targets.length);
      targets.add((h, p.chain));
    }
  }
  totals.files++;
  final random = Random(_seed ^ bytes.length);
  (int, List<int>)? clone;
  for (var i = 0; i < edits; i++) {
    final op = _Op.values[i % _Op.values.length];
    final heaps = versions.heaps;
    final CellProgram program;
    switch (op) {
      case _Op.move:
        if (withBounds.isEmpty) continue;
        final (h, chain) = targets[withBounds[random.nextInt(withBounds.length)]];
        program = versions.moveProgram(
          _at(heaps[h], chain),
          dx: random.nextInt(2 * _maxShift + 1) - _maxShift,
          dy: random.nextInt(2 * _maxShift + 1) - _maxShift,
        );
      case _Op.relabel:
        if (withLabel.isEmpty) continue;
        final (h, chain) = targets[withLabel[random.nextInt(withLabel.length)]];
        final place = _at(heaps[h], chain);
        final text = place.object.label ?? '';
        program = versions.labelProgram(
          place,
          text.endsWith(_mark) ? text.substring(0, text.length - 1) : '$text$_mark',
        );
      case _Op.clone:
        if (versions.maxUid == null) continue;
        final (h, chain) = targets[random.nextInt(targets.length)];
        program = versions.cloneProgram(_at(heaps[h], chain));
        clone = (h, [...chain.sublist(0, chain.length - 1), chain.last + 1]);
      case _Op.delete:
        final at = clone;
        if (at == null) continue;
        clone = null;
        program = versions.deleteProgram(_at(heaps[at.$1], at.$2));
    }
    final t0 = _clock.elapsedTicks;
    try {
      versions.edit(program);
    } on CellEditRefused {
      totals.refused[op] = totals.refused[op]! + 1;
      if (op == _Op.clone) clone = null;
      continue;
    }
    final t1 = _clock.elapsedTicks;
    final built = versions.outline.built;
    versions.heapsAt(versions.root);
    final t2 = _clock.elapsedTicks;
    final measures = totals.samples[op]!;
    measures[_Measure.edit]!.add(_micros(t1 - t0));
    measures[_Measure.refresh]!.add(_micros(t2 - t1));
    measures[_Measure.built]!.add((versions.outline.built - built).toDouble());
    measures[_Measure.written]!.add((versions.cellsWritten * _cellBytes + versions.bytesWritten).toDouble());
    final full = (i + 1) % _fullCheckEvery == 0;
    final from = full ? 0 : i * _heldSample % held.length;
    final count = full ? held.length : min(_heldSample, held.length);
    totals.heldChecks++;
    for (var k = 0; k < count; k++) {
      final j = (from + k) % held.length;
      if (_describe(held[j]) != seen[j]) {
        totals.heldFailures++;
        break;
      }
    }
  }
  final latest = [
    for (final h in versions.heaps)
      for (final p in h.places) _describe(p),
  ];
  final again = CellVersions.parse(versions.serialize());
  final reread = [
    for (final h in again.heaps)
      for (final p in h.places) _describe(p),
  ];
  if (latest.length != reread.length ||
      [for (var k = 0; k < latest.length; k++) latest[k] == reread[k]].contains(false)) {
    totals.roundTripFailures++;
  }
  if ([for (var j = 0; j < held.length; j++) _describe(held[j]) == seen[j]].contains(false)) totals.heldFailures++;
  again.dispose();
  versions.dispose();
}

String _summary(List<double> values) {
  if (values.isEmpty) return '-';
  final sorted = [...values]..sort();
  return [
    for (final q in _percentiles)
      'p$q=${sorted[min(sorted.length - 1, sorted.length * q ~/ _percent)].toStringAsFixed(1)}',
  ].join(' ');
}

void main(List<String> args) {
  var sample = 0;
  int? edits;
  String? path;
  for (final arg in args) {
    if (arg.startsWith(_sampleFlag)) {
      sample = int.parse(arg.substring(_sampleFlag.length));
    } else if (arg.startsWith(_editsFlag)) {
      edits = int.parse(arg.substring(_editsFlag.length));
    } else {
      path = arg;
    }
  }
  final totals = _Totals();
  if (path != null) {
    _run(readCorpusVi(File('${corpusVi.path}/$path')), edits ?? _defaultEdits, totals, largestOnly: true);
  } else {
    final files = listCorpusVis(corpusVi);
    for (var k = 0; k < files.length; k += max(sample, 1)) {
      _run(readCorpusVi(files[k]), edits ?? _defaultSampleEdits, totals, largestOnly: false);
    }
  }
  stdout.writeln('files=${totals.files}');
  for (final op in _Op.values) {
    final m = totals.samples[op]!;
    final over = [
      m[_Measure.written]!.where((v) => v > _budgetBytes).length,
      m[_Measure.refresh]!.where((v) => v > _refreshBudgetMicros).length,
    ];
    stdout.writeln(
      '${op.name}: n=${m[_Measure.edit]!.length} refused=${totals.refused[op]} '
      'edit_us[${_summary(m[_Measure.edit]!)}] refresh_us[${_summary(m[_Measure.refresh]!)}] '
      'built[${_summary(m[_Measure.built]!)}] written[${_summary(m[_Measure.written]!)}] '
      'over_16k=${over[0]} refresh_over_1ms=${over[1]}',
    );
  }
  stdout.writeln(
    'held_checks=${totals.heldChecks} held_failures=${totals.heldFailures} round_trip_failures=${totals.roundTripFailures}',
  );
  if (totals.heldFailures + totals.roundTripFailures != 0) exitCode = 1;
}
