import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/types_view.dart';

import 'rsrc_fixture.dart';

LwDoc _docWithTypes() => LwDocument.parse(
  rsrcImage([
    FixtureSection(
      'VCTP',
      Uint8List.fromList([
        0, 0, 0, 4, //
        0, 12, 0x40, 0x21, 6, ...'status'.codeUnits, 0,
        0, 11, 0x40, 0x03, 0, 4, ...'code'.codeUnits, 0,
        0, 20, 0x40, 0x50, 0, 2, 0, 0, 0, 1, 9, ...'error out'.codeUnits,
        0, 33, 0x40, 0x16,
        0,
        2,
        6,
        ...'Rising'.codeUnits,
        7,
        ...'Falling'.codeUnits,
        0,
        0,
        9,
        ...'Direction'.codeUnits,
        0, 0,
      ]),
    ),
    const FixtureSection('DTHP', [0, 0]),
  ]),
).doc;

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

void main() {
  testWidgets('renders enums with items and clusters with typed fields', (
    tester,
  ) async {
    await _pump(tester, ViTypesView(document: _docWithTypes()));
    final text = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(text, contains("#3 enumU16 'Direction' { Rising, Falling }"));
    expect(text, contains("#2 cluster 'error out' { #0, #1 }"));
    expect(text, contains("#0 boolean 'status'"));
    expect(text, contains("#1 i32 'code'"));
  });

  testWidgets('font size can be increased and decreased', (tester) async {
    await _pump(tester, ViTypesView(document: _docWithTypes()));
    double fontOf() => tester
        .widget<SelectableText>(find.byType(SelectableText))
        .style!
        .fontSize!;
    final initial = fontOf();
    await tester.tap(find.byTooltip('Larger text'));
    await tester.pump();
    expect(fontOf(), greaterThan(initial));
    await tester.tap(find.byTooltip('Smaller text'));
    await tester.pump();
    expect(fontOf(), initial);
  });

  testWidgets('shows an honest empty state when there are no types', (
    tester,
  ) async {
    await _pump(tester, ViTypesView(document: null));
    expect(find.textContaining('holds no data types'), findsOneWidget);
  });
}
