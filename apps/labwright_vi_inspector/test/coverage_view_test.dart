import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/coverage_view.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_fixture.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

const int _opaqueBytes = 64;

void main() {
  testWidgets('no document shows an honest empty state', (tester) async {
    await _pump(tester, ViCoverageView(document: null));
    expect(find.textContaining('unavailable'), findsOneWidget);
  });

  testWidgets(
    'an opaque section counts as undecoded, a decoded one as decoded',
    (tester) async {
      final doc = RsrcDocument.parse(
        rsrcImage([
          FixtureSection('TITL', pascal('A title')),
          FixtureSection('XOPQ', Uint8List(_opaqueBytes)),
        ]),
      );
      await _pump(tester, ViCoverageView(document: doc));
      expect(find.text('Content decoded'), findsOneWidget);
      expect(find.text('11.1%'), findsOneWidget);
      expect(find.textContaining('XOPQ (1 opaque)'), findsOneWidget);
      expect(find.text('TITL'), findsOneWidget);
    },
  );
}
