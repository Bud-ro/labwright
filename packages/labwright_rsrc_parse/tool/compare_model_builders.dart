import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

Map<String, Object?>? _rect(HeapRect? r) => r == null ? null : {'t': r.top, 'l': r.left, 'b': r.bottom, 'r': r.right};

Map<String, Object?> _heapExtra(HeapObject o) => {
  'termBounds': _rect(o.termBounds),
  'objFlags': o.objFlags,
  'typeDescIdx': o.typeDescIdx,
  'colors': [o.bgRgb, o.fgRgb, o.contentRgb, o.chromeRgb],
  'labelModeWord': o.labelModeWord,
  'arrayIndex': o.arrayIndex,
  'displayFormat': o.displayFormat,
  'textStyleRuns': [for (final run in o.textStyleRuns) '${run.start}:${run.fontId}'],
  'labelFont': o.labelFont?.name,
  'refs': {
    for (final kind in HeapRefKind.values)
      if (o.refsOf(kind) case final targets?) kind.name: targets,
  },
};

Map<String, Object?> _bdExtra(BdObject o) => {
  ..._heapExtra(o),
  'termBmp': o.termBmp,
  if (o.constant case final c?)
    'constant': {
      'raw': c.raw?.toList(),
      'scalar': c.scalar,
      'text': c.text,
      'numeric': c.numeric,
      'bool': c.boolValue,
      'array': c.array,
      'textArray': c.textArray,
      'dims': c.arrayDims,
    },
  if (o.frames case final f?) 'frames': {'dIdx': f.dIdx},
  if (o.caseFrames case final f?)
    'case': {
      'default': f.defaultFrameIndex,
      'ranges': [
        for (final r in f.selectorRanges) [r.low, r.high, r.lowBound?.name, r.highBound?.name, r.frame],
      ],
      'strings': f.selectorStrings,
    },
  if (o.signal case final s?) 'signal': {'wire': s.wireTableRaw?.toList(), 'kind': s.lastSignalKind},
  if (o.foreignCall case final f?) 'call': [f.libraryPath, f.entryPoint],
  if (o.panelTerminal case final p?) 'indicator': p.isIndicator,
};

Map<String, Object?> _fpExtra(FpObject o) => {
  ..._heapExtra(o),
  if (o.numericRange case final r?) 'range': [r.min, r.max],
  if (o.graph case final g?) 'graph': [g.plotNames, g.plotColors],
  if (o.dataObject case final d?) 'conNum': d.conNum,
  'indicator': o.isIndicator,
};

Map<String, Object?> _wire(ViWire w) => {
  'signal': w.signalOid,
  'ends': w.endpointOids,
  'anchors': [for (final r in w.endpointAnchors) _rect(r)],
  'attach': [for (final r in w.endpointAttachRects) _rect(r)],
  'points': w.routePoints?.map((p) => [p.x, p.y]).toList(),
  'type': w.typeKind?.name,
};

Map<String, Object?> serialize(ViModel m) => {
  ...viModelToJson(m),
  'bdExtra': [
    for (final d in m.blockDiagrams) [for (final o in d.objects) _bdExtra(o)],
  ],
  'fpExtra': [
    for (final p in m.frontPanels) [for (final o in p.objects) _fpExtra(o)],
  ],
  'wires': [
    for (final d in m.blockDiagrams) [for (final w in d.wires) _wire(w)],
  ],
};

String _model(Uint8List bytes, ViModelBuilder builder) {
  viModelBuilder = builder;
  try {
    final model = buildViModel(bytes);
    try {
      return jsonEncode(serialize(model), toEncodable: (o) => o.toString());
    } finally {
      model.dispose();
    }
  } catch (error) {
    return 'error ${error.runtimeType}';
  }
}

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
    final today = _model(bytes, ViModelBuilder.tables), cells = _model(bytes, builder);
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
