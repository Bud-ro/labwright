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

Finder _treeLine(LwTable table, int row) => find.descendant(
  of: find.byKey(const Key('tree')),
  matching: find.byKey(ValueKey('tree-${table.index << 32 | row}')),
);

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
          for (final t in map.tallies) {
            final body = map.bodies[t.section];
            final nested = doc.sections.bodyTable(t.section) == LwTable.file;
            if (body.end - body.start != t.bytes ||
                !nested && t.located != t.undecoded) {
              mismatches.add(
                '${file.path} ${doc.sectionTag(t.section)} ${t.located} of ${t.undecoded}',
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
    await pumpUntilFound(tester, find.byKey(const Key('tree')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await _shot(tester, 'a_diagram_heap_record');
    await _goTo(tester, 'type #12');
    await _shot(tester, 'b_type_row');
    await _goTo(tester, 'link #0');
    await _shot(tester, 'c_link_row');
    await tester.tap(find.byKey(const Key('next-undecoded')));
    await tester.pump();
    await _shot(tester, 'd_undecoded_range');
  }, tags: 'corpus');

  for (final path in _largest) {
    testWidgets(
      'the inspector opens, follows a run to a record and finds what points at it in $path',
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
        await tester.tap(find.byKey(const Key('link-records')));
        await tester.pump();
        await tester.tap(
          find
              .descendant(
                of: find.byKey(const Key('run')),
                matching: find.textContaining('record #'),
              )
              .at(3),
        );
        await tester.pump();
        final click = watch.elapsedMilliseconds;
        expect(find.byKey(const Key('heap-context')), findsOneWidget);
        watch.reset();
        await pumpUntilFound(tester, find.byKey(const Key('referrers')));
        printOnFailure(
          'open $open ms, click $click ms, what points here ${watch.elapsedMilliseconds} ms',
        );
        stdout.writeln(
          '$path: open $open ms, click $click ms, what points here ${watch.elapsedMilliseconds} ms',
        );
        await tester.tap(
          find.byKey(const Key('next-undecoded')).hitTestable().first,
          warnIfMissed: false,
        );
        await tester.pump();
        expect(find.byKey(const Key('breadcrumb')), findsOneWidget);
      },
      tags: 'corpus',
    );
    testWidgets(
      'the tree reveals the deepest record of the largest heap and expands its run in $path',
      (tester) async {
        final doc = LwDocument.parse(
          File('${corpusVi.path}/$path').readAsBytesSync(),
        );
        final section =
            [
              for (var s = 0; s < doc.sections.length; s++)
                if (doc.sections.bodyTable(s) == LwTable.heaps) s,
            ].reduce(
              (a, b) =>
                  doc.heaps.recordsCount(doc.sections.body(a)) >=
                      doc.heaps.recordsCount(doc.sections.body(b))
                  ? a
                  : b,
            );
        final heap = doc.sections.body(section);
        final first = doc.heaps.recordsFirst(heap);
        final count = doc.heaps.recordsCount(heap);
        var deepest = first, depth = 0;
        final open = <int>[];
        for (var r = first; r < first + count; r++) {
          while (open.isNotEmpty && doc.records.end(open.last) <= r) {
            open.removeLast();
          }
          if (open.length > depth) (deepest, depth) = (r, open.length);
          if (doc.records.end(r) > r + 1) open.add(r);
        }
        await pumpBody(
          tester,
          BlockHexView(document: doc, section: section),
          view: const Size(1800, 1200),
        );
        final watch = Stopwatch()..start();
        await _goTo(tester, 'record #$deepest');
        await pumpUntilFound(tester, _treeLine(LwTable.records, deepest));
        final reveal = watch.elapsedMilliseconds;
        watch.reset();
        final run = find.descendant(
          of: find.byKey(const Key('tree')),
          matching: find.textContaining('records: record #'),
        );
        await tester.drag(find.byKey(const Key('tree')), const Offset(0, 1e7));
        await tester.pump();
        watch.reset();
        await tester.tap(run);
        await tester.pump();
        await tester.tap(run);
        await tester.pump();
        final toggle = watch.elapsedMilliseconds;
        stdout.writeln(
          '$path: $count records, depth $depth, reveal $reveal ms, collapse and expand $toggle ms',
        );
        await _goTo(tester, 'record #$first');
        await tester.pump();
        await _goTo(tester, 'record #$deepest');
        await pumpUntilFound(tester, _treeLine(LwTable.records, deepest));
      },
      tags: 'corpus',
    );
  }
}
