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

void main() {
  testWidgets('no document shows an empty state', (tester) async {
    await _pump(tester, ViCoverageView(document: null));
    expect(find.text('No file is open.'), findsOneWidget);
  });

  testWidgets('lists each resource the library carries whole', (tester) async {
    final file = LwDocument.parse(
      rsrcImage([
        FixtureSection('TITL', pascal('A title')),
        FixtureSection('XOPQ', Uint8List(64), id: 3, name: 'opaque'),
      ]),
    );
    addTearDown(file.release);
    await _pump(tester, ViCoverageView(document: file.doc));
    expect(find.text('1 resources the library carries whole:'), findsOneWidget);
    expect(find.text('XOPQ  id 3  64 B  opaque'), findsOneWidget);
  });
}
