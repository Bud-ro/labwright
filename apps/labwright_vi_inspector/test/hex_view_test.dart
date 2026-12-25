import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/byte_map.dart';
import 'package:labwright_vi_inspector/src/hex_view.dart';
import 'package:labwright_vi_inspector/src/image_clipboard.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';
import 'package:labwright_vi_inspector/src/span_annotations.dart';
import 'package:labwright_vi_inspector/src/vi_icon.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

const int _iconBytes = 128;
const int _opaqueBytes = 12;
const double _offsetWidth = 66;
const double _cellWidth = 21;
const double _asciiWidth = 9;
const double _hexFontSize = 12.5;

final List<FixtureSection> _vi = [
  FixtureSection(
    'BDHb',
    heapBody([
      ...open(0x50, 1),
      ...bounds(10, 20, 30, 40),
      ...open(0x51, 2),
      ...caption('Hi'),
      ...close(),
      ...close(),
    ]),
  ),
  FixtureSection('vers', [0x08, 0x50, 0x80, 0x02, 0, 0, ...pascal('8.5'), 0]),
  FixtureSection('XOPQ', List.filled(_opaqueBytes, 1)),
];

final class _Clipboard implements ImageClipboard {
  final copied = <Uint8List>[];
  @override
  Future<bool> copyPng(Uint8List pngBytes) async {
    copied.add(pngBytes);
    return true;
  }
}

Future<LwDocument> _show(
  WidgetTester tester,
  List<FixtureSection> sections,
  String tag, {
  ImageClipboard clipboard = const SystemImageClipboard(),
}) async {
  final doc = LwDocument.parse(rsrcImage(sections));
  await pumpBody(
    tester,
    BlockHexView(
      document: doc,
      section: _section(doc, tag),
      clipboard: clipboard,
    ),
    view: const Size(1600, 1400),
  );
  return doc;
}

int _section(LwDocument doc, String tag) => [
  for (var s = 0; s < doc.sections.length; s++) s,
].firstWhere((s) => doc.sectionTag(s) == tag);

Future<void> _tapAt(WidgetTester tester, int offset, {double dx = -1}) async {
  final line = find.byKey(Key('hex-line-${offset ~/ 16}'));
  await tester.tapAt(
    tester.getTopLeft(line) +
        Offset(dx >= 0 ? dx : _offsetWidth + _cellWidth * (offset % 16) + 6, 8),
  );
  await tester.pump();
}

Future<void> _tapByteOf(WidgetTester tester, LwDocument doc, int extent) {
  final map = DocumentMap.of(doc);
  return _tapAt(tester, map.starts[extent] - map.bodies[0].start);
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pump();
}

List<String> _detailTexts(WidgetTester tester) => [
  for (final w in tester.widgetList(
    find.descendant(
      of: find.byKey(const Key('detail')),
      matching: find.byWidgetPredicate((w) => w is Text || w is SelectableText),
    ),
  ))
    switch (w) {
      Text(:final data?) || SelectableText(:final data?) => data,
      _ => '',
    },
];

void main() {
  testWidgets(
    'a section shows its own facts and its body row, with no element',
    (tester) async {
      final doc = await _show(tester, _vi, 'vers');
      expect(find.text('Section \'vers\' 0'), findsOneWidget);
      expect(find.text('8.5'), findsWidgets);
      expect(find.text('bytes'), findsNothing);
      await _tapAt(tester, 8);
      expect(find.text('bytes'), findsOneWidget);
      await _tap(tester, 'section-${_section(doc, 'vers')}');
      expect(find.text('bytes'), findsNothing);
    },
  );

  testWidgets('a tap beside the bytes drops the selection', (tester) async {
    await _show(tester, _vi, 'vers');
    await _tapAt(tester, 8);
    expect(find.text('bytes'), findsOneWidget);
    await _tapAt(tester, 8, dx: 10);
    expect(find.text('bytes'), findsNothing);
    expect(find.text('Section \'vers\' 0'), findsOneWidget);
  });

  testWidgets(
    'a heap section opens to its roots, a root to its children, and a node selects its object',
    (tester) async {
      final doc = await _show(tester, _vi, 'BDHb');
      expect(find.byKey(const Key('object-0')), findsNothing);
      await _tap(tester, 'toggle-${~0}');
      expect(find.byKey(const Key('object-1')), findsNothing);
      await _tap(tester, 'toggle-0');
      await _tap(tester, 'object-1');
      final map = DocumentMap.of(doc);
      final object = map.span(
        doc.extentOf(LwTable.records, doc.objects.record(1)),
      );
      final length = object.end - object.start;
      expect(
        find.text(
          '$length bytes (0x${length.toRadixString(16)}) at 0x${(object.start - map.bodies[0].start).toRadixString(16)}',
        ),
        findsOneWidget,
      );
      expect(
        length,
        greaterThan(
          map.ends[doc.extentOf(LwTable.records, doc.objects.record(1))] -
              object.start,
        ),
      );
      expect(find.text(doc.className(1)), findsWidgets);
    },
  );

  testWidgets('a byte inside a nested object reveals its node', (tester) async {
    final doc = await _show(tester, _vi, 'BDHb');
    await _tapByteOf(
      tester,
      doc,
      doc.extentOf(LwTable.records, doc.objects.record(1) + 1),
    );
    expect(find.byKey(const Key('object-1')), findsOneWidget);
    expect(_detailTexts(tester), containsAll(['Object', '2']));
  });

  testWidgets('no offset in the details is negative', (tester) async {
    final doc = await _show(tester, _vi, 'BDHb');
    expect(_detailTexts(tester).where((t) => t.contains('0x-')), isEmpty);
    await _tapAt(tester, 0);
    expect(_detailTexts(tester).where((t) => t.contains('0x-')), isEmpty);
    await _tap(tester, 'section-${_section(doc, 'vers')}');
    expect(_detailTexts(tester).where((t) => t.contains('0x-')), isEmpty);
  });

  testWidgets('next undecoded jumps to the opaque section, which says so', (
    tester,
  ) async {
    await _show(tester, _vi, 'vers');
    await _tap(tester, 'next-undecoded');
    expect(_detailTexts(tester), containsAll(['opaques #0', 'undecoded']));
  });

  test(
    'a pascal text names its length outside fields and its text decoded',
    () {
      final doc = LwDocument.parse(rsrcImage(_vi));
      final map = DocumentMap.of(doc);
      final body = map.bodies[_section(doc, 'vers')].start;
      ByteClass at(int offset) =>
          map.classAt(body + offset, map.innermost(body + offset));
      expect(
        [at(6), at(7), at(9)],
        [ByteClass.outsideFields, ByteClass.decoded, ByteClass.decoded],
      );
    },
  );

  testWidgets(
    'an ICON block renders its icon square and copies it as a 32x32 PNG',
    (tester) async {
      final clipboard = _Clipboard();
      await _show(
        tester,
        [
          FixtureSection(
            'ICON',
            List.generate(_iconBytes, (i) => i.isEven ? 0xA5 : 0x5A),
          ),
        ],
        'ICON',
        clipboard: clipboard,
      );
      expect(
        tester.getSize(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is LegacyIconPainter,
          ),
        ),
        const Size.square(128),
      );
      await _tap(tester, 'copy-png');
      final png = img.decodePng(clipboard.copied.single)!;
      expect((png.width, png.height), (ViIcon.width, ViIcon.height));
    },
  );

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
    await _show(tester, [
      const FixtureSection('XOPQ', [0xd4, 0x1d, 0x8c, 0xd9]),
    ], 'XOPQ');
    await _tap(tester, 'copy');
    expect((log.single.arguments as Map)['text'], 'd41d8cd9');
  });

  testWidgets('a glyph of the monospace face fits its hex and ASCII cells', (
    tester,
  ) async {
    await tester.runAsync(loadMonospaceFont);
    final advance = (TextPainter(
      text: const TextSpan(
        text: 'W',
        style: TextStyle(fontFamily: monospace, fontSize: _hexFontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout()).width;
    expect(advance, lessThanOrEqualTo(_asciiWidth));
    expect(2 * advance, lessThanOrEqualTo(_cellWidth));
  });
}
