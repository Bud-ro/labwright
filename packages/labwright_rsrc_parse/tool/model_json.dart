import 'dart:convert';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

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

Map<String, Object?> modelJson(ViModel m) => {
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

bool sameModelJson(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> x, final Map<Object?, Object?> y) =>
    x.length == y.length && x.keys.every((k) => y.containsKey(k) && sameModelJson(x[k], y[k])),
  (final List<Object?> x, final List<Object?> y) =>
    x.length == y.length && Iterable<int>.generate(x.length).every((i) => sameModelJson(x[i], y[i])),
  (final double x, final double y) => x == y || (x.isNaN && y.isNaN),
  _ => a == b,
};

Object? modelJsonOrError(Uint8List bytes, ViModelBuilder builder) {
  final was = viModelBuilder;
  viModelBuilder = builder;
  try {
    final model = buildViModel(bytes);
    try {
      return modelJson(model);
    } finally {
      model.dispose();
    }
  } catch (error) {
    return 'error ${error.runtimeType}: $error';
  } finally {
    viModelBuilder = was;
  }
}

String modelJsonText(ViModel model) => jsonEncode(modelJson(model), toEncodable: (o) => o.toString());

String modelJsonOf(Uint8List bytes, ViModelBuilder builder) {
  final was = viModelBuilder;
  viModelBuilder = builder;
  try {
    final model = buildViModel(bytes);
    try {
      return modelJsonText(model);
    } finally {
      model.dispose();
    }
  } catch (error) {
    return 'error ${error.runtimeType}: $error';
  } finally {
    viModelBuilder = was;
  }
}
