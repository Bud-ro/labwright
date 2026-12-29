/// Renders corpus VIs to PNGs under `build/render_snapshots/`:
///     flutter test tool/render_snapshots.dart
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwDocSource, LwDocument, LwException;
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/diagram_view.dart';
import 'package:labwright_vi_inspector/src/front_panel_view.dart';

import '../test/util.dart';

const _curatedVis = [
  'vi-corpus/sources/picotech__picosdk-ni-labview-examples/ps2000a/PicoScope2000aExampleStreamingMSO.vi',
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/src/_TEST/test message before initialize.vi',
];

/// `--dart-define=RENDER_SWEEP=true` renders ~100 VIs instead of the curated two.
const bool _sweep = bool.fromEnvironment('RENDER_SWEEP');
const int _sweepTarget = 100;

List<String> _diverseSample(Directory corpus) {
  final bySource = <String, List<File>>{};
  final roots = [
    Directory('${corpus.path}/vi-corpus/sources'),
    Directory('${corpus.path}/vi-snippets'),
  ];
  for (final entry in roots.expand(
    (root) => root.listSync().whereType<Directory>(),
  )) {
    final files =
        entry
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.vi'))
            .toList()
          ..sort((a, b) => a.lengthSync().compareTo(b.lengthSync()));
    if (files.isNotEmpty) bySource[entry.path.split('/').last] = files;
  }
  final perSource = (_sweepTarget / bySource.length).ceil();
  final picks = <String>[];
  for (final files in bySource.values) {
    for (var i = 0; i < perSource && picks.length < _sweepTarget; i++) {
      final index = files.length <= perSource
          ? i
          : (i * (files.length - 1)) ~/ (perSource - 1).clamp(1, 1 << 30);
      if (index >= files.length) break;
      picks.add(files[index].path.substring(corpus.path.length + 1));
    }
  }
  return picks;
}

void main() {
  final corpus = corpusVi;
  final outDir = Directory('build/render_snapshots')
    ..createSync(recursive: true);

  final sample = _sweep ? _diverseSample(corpus) : _curatedVis;
  // ignore: avoid_print
  print('render snapshots: ${sample.length} VIs (sweep=$_sweep)');
  for (final rel in sample) {
    final file = File('${corpus.path}/$rel');
    if (!file.existsSync()) continue;
    final shortName = rel
        .split('/')
        .last
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

    Future<void> snapTest(String label, {required bool isFrontPanel}) async {
      testWidgets('render $shortName $label', (tester) async {
        final clock = Stopwatch()..start();
        int lap() {
          final ms = clock.elapsedMilliseconds;
          clock.reset();
          return ms;
        }

        await loadRealTextFont();
        final fontMs = lap();
        final LwDocument document;
        try {
          document = LwDocument.parse(
            file.readAsBytesSync(),
            source: file.path.endsWith('.png')
                ? LwDocSource.snippet
                : LwDocSource.rsrc,
          );
        } on LwException {
          return;
        }
        final table = isFrontPanel ? null : DiagramScene.of(document);
        final modelMs = lap();
        if (isFrontPanel
            ? document.doc.vi?.frontPanel.root == null
            : table!.isEmpty) {
          return;
        }
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: key,
                child: isFrontPanel
                    ? FrontPanelView(document: document)
                    : ViDiagramView(table: table),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        final pumpMs = lap();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final rasterMs = lap();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final encodeMs = lap();
          final path = '${outDir.path}/$shortName.$label.png';
          File(path).writeAsBytesSync(png!.buffer.asUint8List());
          // ignore: avoid_print
          print(
            'wrote $path  font=${fontMs}ms model=${modelMs}ms '
            'pump=${pumpMs}ms raster=${rasterMs}ms encode=${encodeMs}ms',
          );
        });
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }

    snapTest('bd', isFrontPanel: false);
    snapTest('fp', isFrontPanel: true);
  }
}
