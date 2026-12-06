import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/hex_view.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';
import 'package:labwright_vi_inspector/src/span_annotations.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

const int _iconBytes = 128;
const int _opaqueBytes = 12;

Future<RsrcDocument> _show(
  WidgetTester tester,
  List<FixtureSection> sections,
  String tag,
) async {
  final doc = RsrcDocument.parse(rsrcImage(sections));
  final section = [
    for (var s = 0; s < doc.sections.length; s++) s,
  ].firstWhere((s) => doc.sectionTag(s) == tag);
  await pumpBody(
    tester,
    BlockHexView(document: doc, section: section),
    view: const Size(1200, 1400),
  );
  return doc;
}

void main() {
  testWidgets(
    'heap records are rows named by their shape, attribute and class',
    (tester) async {
      await _show(tester, [
        FixtureSection(
          'BDHb',
          heapBody([
            ...open(0x50, 1),
            ...bounds(10, 20, 30, 40),
            ...caption('Hi'),
            ...close(),
          ]),
        ),
      ], 'BDHb');
      expect(find.textContaining('lw_heap'), findsWidgets);
      expect(find.textContaining('object 0x'), findsWidgets);
      expect(find.textContaining('bytes 0x'), findsWidgets);
      await tester.tap(find.textContaining('object 0x').first);
      await tester.pump();
      expect(find.textContaining('shape = '), findsOneWidget);
    },
  );

  testWidgets('a declared section shows its head row field by field', (
    tester,
  ) async {
    await _show(tester, [
      FixtureSection('vers', [
        0x08,
        0x50,
        0x80,
        0x02,
        0,
        0,
        ...pascal('8.5'),
        0,
      ]),
    ], 'vers');
    expect(find.text('lw_version'), findsOneWidget);
    expect(find.textContaining('version_text: "8.5"'), findsOneWidget);
  });

  testWidgets('an opaque section reports every byte undecoded', (tester) async {
    await _show(tester, [
      FixtureSection('XOPQ', List.filled(_opaqueBytes, 1)),
    ], 'XOPQ');
    expect(find.textContaining('$_opaqueBytes B undecoded'), findsOneWidget);
  });

  testWidgets('an ICON block renders its 32x32 icon', (tester) async {
    await _show(tester, [
      FixtureSection(
        'ICON',
        List.generate(_iconBytes, (i) => i.isEven ? 0xA5 : 0x5A),
      ),
    ], 'ICON');
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is LegacyIconPainter,
      ),
      findsOneWidget,
    );
  });

  testWidgets('copy menu puts the block bytes on the clipboard as hex', (
    tester,
  ) async {
    final log = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') log.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _show(tester, [
      const FixtureSection('XOPQ', [0xd4, 0x1d, 0x8c, 0xd9]),
    ], 'XOPQ');
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy XOPQ as hex'));
    await tester.pump();
    expect(log, hasLength(1));
    expect((log.single.arguments as Map)['text'], 'd41d8cd9');
  });
}
