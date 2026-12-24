import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/byte_map.dart';
import 'package:labwright_vi_inspector/src/hex_view.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';
import 'package:labwright_vi_inspector/src/span_annotations.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

const int _iconBytes = 128;
const int _opaqueBytes = 12;
const double _offsetWidth = 66;
const double _cellWidth = 21;

final List<FixtureSection> _vi = [
  FixtureSection(
    'BDHb',
    heapBody([
      ...open(0x50, 1),
      ...bounds(10, 20, 30, 40),
      ...caption('Hi'),
      ...close(),
    ]),
  ),
  FixtureSection('vers', [0x08, 0x50, 0x80, 0x02, 0, 0, ...pascal('8.5'), 0]),
  FixtureSection('XOPQ', List.filled(_opaqueBytes, 1)),
];

Future<LwDocument> _show(
  WidgetTester tester,
  List<FixtureSection> sections,
  String tag,
) async {
  final doc = LwDocument.parse(rsrcImage(sections));
  final section = [
    for (var s = 0; s < doc.sections.length; s++) s,
  ].firstWhere((s) => doc.sectionTag(s) == tag);
  await pumpBody(
    tester,
    BlockHexView(document: doc, section: section),
    view: const Size(1600, 1400),
  );
  return doc;
}

Future<void> _tapByte(WidgetTester tester, int offset) async {
  final line = find.byKey(Key('hex-line-${offset ~/ 16}'));
  final origin = tester.getTopLeft(line);
  await tester.tapAt(
    origin + Offset(_offsetWidth + _cellWidth * (offset % 16) + 6, 8),
  );
  await tester.pump();
}

String _breadcrumb(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(
      of: find.byKey(const Key('breadcrumb')),
      matching: find.byType(Text),
    ),
  ))
    if (t.data case final d? when d.trim() != '›' && d.trim() != '›  …  ›') d,
].join(' > ');

void main() {
  testWidgets('a section opens at its head row', (tester) async {
    await _show(tester, _vi, 'vers');
    expect(
      _breadcrumb(tester),
      'file \'LVIN\' > section \'vers\' 0 > versions #0',
    );
  });

  testWidgets(
    'a byte shows the chain from the file to the row that holds it, and back returns',
    (tester) async {
      await _show(tester, _vi, 'vers');
      await _tapByte(tester, 8);
      expect(
        _breadcrumb(tester),
        contains('file \'LVIN\' > section \'vers\' 0 > versions #0'),
      );
      expect(_breadcrumb(tester), endsWith('versions #0 > byte 0x8'));
      await tester.tap(find.byKey(const Key('back')));
      await tester.pump();
      expect(_breadcrumb(tester), isNot(contains('byte 0x')));
    },
  );

  testWidgets('next undecoded jumps to the opaque section, which says so', (
    tester,
  ) async {
    await _show(tester, _vi, 'vers');
    await tester.tap(find.byKey(const Key('next-undecoded')));
    await tester.pump();
    expect(_breadcrumb(tester), contains('opaques #0'));
    expect(
      find.text('no: the reader does not read this section'),
      findsOneWidget,
    );
  });

  testWidgets('a byte inside an object shows its oid and class', (
    tester,
  ) async {
    final doc = await _show(tester, _vi, 'BDHb');
    final map = DocumentMap.of(doc);
    final inner = doc.extentOf(LwTable.records, doc.objects.record(0) + 1);
    await _tapByte(tester, map.starts[inner] - map.bodies[0].start);
    expect(_breadcrumb(tester), contains('oid 1 ${doc.className(0)}'));
    expect(find.text('Object'), findsOneWidget);
    expect(find.text(doc.className(0)), findsOneWidget);
  });

  testWidgets(
    'go to finds a record by oid, a byte by offset and a section by tag',
    (tester) async {
      final doc = await _show(tester, _vi, 'vers');
      Future<void> goTo(String q) async {
        await tester.enterText(find.byKey(const Key('go-to')), q);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }

      await goTo('oid 1');
      expect(_breadcrumb(tester), endsWith('oid 1 ${doc.className(0)}'));
      await goTo('XOPQ');
      expect(_breadcrumb(tester), endsWith('section \'XOPQ\' 0 > opaques #0'));
      await goTo('vers');
      await goTo('0x8');
      expect(_breadcrumb(tester), endsWith('versions #0 > byte 0x8'));
    },
  );

  testWidgets('an ICON block renders its 32x32 icon square', (tester) async {
    await _show(tester, [
      FixtureSection(
        'ICON',
        List.generate(_iconBytes, (i) => i.isEven ? 0xA5 : 0x5A),
      ),
    ], 'ICON');
    expect(
      tester.getSize(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is LegacyIconPainter,
        ),
      ),
      const Size.square(128),
    );
  });

  testWidgets('copy puts the selected bytes on the clipboard as hex', (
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
    final doc = await _show(tester, [
      const FixtureSection('XOPQ', [0xd4, 0x1d, 0x8c, 0xd9]),
    ], 'XOPQ');
    expect(doc.sectionTag(0), 'XOPQ');
    await tester.tap(find.byKey(const Key('copy')));
    await tester.pump();
    expect((log.single.arguments as Map)['text'], 'd41d8cd9');
  });
}
