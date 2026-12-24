import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/byte_map.dart';
import 'package:labwright_vi_inspector/src/hex_view.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';
import 'package:material_ui/material_ui.dart';

import 'util.dart';

const List<String> _largest = [
  'vi-corpus/sources/PRIrvin__XY-Utilities/tests/CISS Data.vi',
  'vi-corpus/sources/EliMattingly22__Simple_Impedance_Analyzer/LabView/Impedance_Analyzer_Main.vi',
];

int _largestSection(LwDocument doc, String tag) => [
  for (var s = 0; s < doc.sections.length; s++)
    if (doc.sectionTag(s) == tag) s,
].reduce((a, b) => doc.bodyLength(a) >= doc.bodyLength(b) ? a : b);

const Key _shotKey = Key('shot');

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_shotKey),
    );
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/inspector_shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _goTo(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const Key('go-to')), q);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
}

Future<void> _loadFonts() async {
  final icons = File(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
        .load();
  }
  for (final family in ['Roboto', 'monospace']) {
    final loader = FontLoader(family)
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/selawk.ttf').readAsBytesSync(),
          ),
        ),
      );
    await loader.load();
  }
}

void main() {
  test(
    'every section body has its coverage length, and every undecoded byte its coverage counts is placed',
    () {
      final mismatches = <String>[];
      for (final ext in ['.vi', '.ctl', '.vit', '.vim', '.llb', '.png']) {
        for (final file in corpusFiles(corpusVi, ext)) {
          final LwDocument doc;
          try {
            final bytes = file.readAsBytesSync();
            doc = ext == '.png'
                ? LwDocument.parsePng(bytes)
                : LwDocument.parse(bytes);
          } on LwException {
            continue;
          }
          final map = DocumentMap.of(doc);
          final located = <int, int>{};
          for (var u = 0; u < doc.undecodedRanges.length; u++) {
            final s = doc.undecodedRanges.section(u);
            located[s] = (located[s] ?? 0) + doc.undecodedRanges.len(u);
          }
          for (var c = 0; c < doc.coverages.length; c++) {
            final s = doc.coverages.section(c);
            final body = map.bodies[s];
            final nested = doc.sections.bodyTable(s) == LwTable.file;
            final placed = located[s] ?? 0;
            if (body.end - body.start != doc.coverages.inflatedLen(c) ||
                !nested && placed != doc.coverages.undecoded(c)) {
              mismatches.add(
                '${file.path} ${doc.sectionTag(s)} $placed of ${doc.coverages.undecoded(c)}',
              );
            }
          }
          doc.dispose();
        }
      }
      expect(mismatches, isEmpty);
    },
    tags: 'corpus',
  );

  testWidgets('screenshots of the inspector on a real VI', (tester) async {
    await tester.runAsync(_loadFonts);
    final doc = LwDocument.parse(
      File('${corpusVi.path}/${_largest.last}').readAsBytesSync(),
    );
    await pumpBody(
      tester,
      RepaintBoundary(
        key: _shotKey,
        child: Material(
          child: BlockHexView(
            document: doc,
            section: _largestSection(doc, 'BDHb'),
          ),
        ),
      ),
      view: const Size(1800, 1100),
      theme: ThemeData.dark(useMaterial3: true),
    );
    await _goTo(tester, '0x3a0');
    await _shot(tester, 'a_diagram_heap_byte');
    await _goTo(tester, 'oid ${doc.objects.oid(doc.objects.length ~/ 2)}');
    await _shot(tester, 'c_object');
    await tester.tap(find.byKey(const Key('next-undecoded')));
    await tester.pump();
    await _shot(tester, 'b_undecoded_range');
  }, tags: 'corpus');

  for (final path in _largest) {
    testWidgets(
      'the inspector opens, places a tapped byte, goes to an oid and steps to the next undecoded range in $path',
      (tester) async {
        final doc = LwDocument.parse(
          File('${corpusVi.path}/$path').readAsBytesSync(),
        );
        final watch = Stopwatch()..start();
        await pumpBody(
          tester,
          BlockHexView(document: doc, section: _largestSection(doc, 'BDHb')),
          view: const Size(1800, 1200),
        );
        final open = watch.elapsedMilliseconds;
        watch.reset();
        await tester.tap(find.byKey(const Key('hex-line-0')));
        await tester.pump();
        final tap = watch.elapsedMilliseconds;
        expect(find.textContaining('byte 0x'), findsOneWidget);
        watch.reset();
        await _goTo(tester, 'oid ${doc.objects.oid(doc.objects.length - 1)}');
        final oid = watch.elapsedMilliseconds;
        expect(find.text('Object'), findsOneWidget);
        watch.reset();
        if (doc.undecodedRanges.length > 0) {
          await tester.tap(find.byKey(const Key('next-undecoded')));
          await tester.pump();
          expect(find.byKey(const Key('detail')), findsOneWidget);
        }
        stdout.writeln(
          '$path: open $open ms, tap $tap ms, go to oid $oid ms, '
          'next undecoded ${watch.elapsedMilliseconds} ms',
        );
      },
      tags: 'corpus',
    );
  }
}
