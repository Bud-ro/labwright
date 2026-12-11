import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/bd_oracle.dart';
import 'package:labwright_vi_inspector/src/diagram_view.dart';
import 'package:labwright_vi_inspector/src/front_panel_view.dart';
import 'package:labwright_vi_inspector/src/types_view.dart';
import 'package:labwright_vi_inspector/src/vi_screen.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: home));
}

const int _componentBytes = 78000;

void main() {
  testWidgets('starts empty, loads the demo VI, and shows its details', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    expect(
      find.textContaining('Drag a .vi or a VI-snippet .png'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('demo')));
    await pumpUntilFound(tester, find.text('demo.vi'));
    expect(find.text('demo.vi'), findsWidgets);
    expect(find.text('Block diagram (logic)'), findsOneWidget);
    expect(find.text('BDHb'), findsWidgets);
    expect(find.byKey(const Key('copy-path')), findsOneWidget);
  });

  testWidgets('the Coverage tab surfaces decoded coverage for the demo VI', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    await tester.tap(find.byKey(const Key('demo')));
    await pumpUntilFound(tester, find.text('Coverage'));
    await tester.tap(find.text('Coverage'));
    await tester.pumpAndSettle();
    expect(find.text('Decoded coverage'), findsOneWidget);
    expect(find.text('Content decoded'), findsOneWidget);
    expect(find.text('Deviations'), findsOneWidget);
  });

  testWidgets('shows decoded version/title and the component summary', (
    tester,
  ) async {
    final doc = RsrcDocument.parse(
      rsrcImage([
        FixtureSection('LVSR', Uint8List(96), name: 'My VI.vi'),
        FixtureSection('vers', [
          0x10,
          0x00,
          0x80,
          0x00,
          0,
          0,
          ...pascal('10.0'),
          0,
        ]),
        FixtureSection('TITL', pascal('My Example')),
        FixtureSection('BDEx', Uint8List(_componentBytes)),
        FixtureSection('FPHb', heapBody(const [])),
      ]),
    );
    await _pump(
      tester,
      ViInspectorScreen(initialDocument: doc, initialSource: 'test'),
    );
    expect(find.text('LabVIEW version'), findsOneWidget);
    expect(find.text('10.0'), findsWidgets);
    expect(find.text('My Example'), findsOneWidget);
    expect(find.text('Components (by decompressed size)'), findsOneWidget);
    expect(find.text('BDEx'), findsWidgets);
    expect(find.textContaining('76.2 KB'), findsWidgets);
    expect(find.text('Block inventory'), findsOneWidget);
    expect(find.textContaining('Front-panel object heap'), findsOneWidget);
  });

  testWidgets('surfaces the owning library (LIBN)', (tester) async {
    final doc = RsrcDocument.parse(
      rsrcImage([
        FixtureSection('LVSR', Uint8List(96), name: 'Library Member.vi'),
        FixtureSection('LIBN', [0, 0, 0, 1, ...pascal('MQTT Server.lvlib')]),
      ]),
    );
    await _pump(
      tester,
      ViInspectorScreen(initialDocument: doc, initialSource: 'test'),
    );
    expect(find.text('Owning library'), findsOneWidget);
    expect(find.text('MQTT Server.lvlib'), findsOneWidget);
  });

  testWidgets('tapping an embedded file opens it in the inspector', (
    tester,
  ) async {
    final doc = RsrcDocument.parse(
      rsrcImage([
        FixtureSection('LVSR', Uint8List(96), name: 'Outer.vi'),
        FixtureSection(
          'XVIN',
          demoViImage(name: 'NestedDemo.vi'),
          name: 'inner.vi',
        ),
      ]),
    );
    await _pump(
      tester,
      ViInspectorScreen(initialDocument: doc, initialSource: 'test'),
    );
    expect(find.text('Embedded VIs (1)'), findsOneWidget);
    expect(find.text('inner.vi'), findsOneWidget);

    await tester.tap(find.text('inner.vi'));
    await pumpUntilFound(tester, find.text('NestedDemo.vi'));
    expect(find.text('NestedDemo.vi'), findsWidgets);
  });

  testWidgets('dropping a VI-snippet PNG loads its embedded VI + Oracle tab', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    final dir = Directory.systemTemp.createTempSync('snippet_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final snippetPath = '${dir.path}/demo_snippet.png';
    final plainPath = '${dir.path}/plain.png';
    await tester.runAsync(() async {
      final rgba = Uint8List(60 * 60 * 4)..fillRange(0, 60 * 60 * 4, 0xff);
      final png = await imageToPng(await imageFromRgba(rgba, 60, 60));
      File(snippetPath).writeAsBytesSync(spliceNiVi(png, demoViImage()));
      File(plainPath).writeAsBytesSync(png);
    });

    void drop(String path) =>
        tester.widget<DropTarget>(find.byType(DropTarget)).onDragDone!(
          DropDoneDetails(
            files: [DropItemFile(path)],
            localPosition: Offset.zero,
            globalPosition: Offset.zero,
          ),
        );

    drop(snippetPath);
    await pumpUntilFound(tester, find.text('Oracle'));
    expect(find.text('demo.vi'), findsWidgets);
    expect(find.text('Oracle'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('copy-path')))
          .tooltip!
          .contains('snippet:'),
      isTrue,
    );

    drop(plainPath);
    await pumpUntilFound(tester, find.textContaining('no embedded VI'));
    expect(find.textContaining('no embedded VI'), findsOneWidget);
  });

  testWidgets('dropping another VI gives every stateful tab fresh state', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    final dir = Directory.systemTemp.createTempSync('snippet_reload');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = <String>[];
    await tester.runAsync(() async {
      final rgba = Uint8List(60 * 60 * 4)..fillRange(0, 60 * 60 * 4, 0xff);
      final png = await imageToPng(await imageFromRgba(rgba, 60, 60));
      for (final name in ['first.vi', 'second.vi', 'third.vi']) {
        final path = '${dir.path}/$name.png';
        File(path).writeAsBytesSync(spliceNiVi(png, namedViImage(name)));
        paths.add(path);
      }
    });
    void drop(String path) =>
        tester.widget<DropTarget>(find.byType(DropTarget)).onDragDone!(
          DropDoneDetails(
            files: [DropItemFile(path)],
            localPosition: Offset.zero,
            globalPosition: Offset.zero,
          ),
        );

    drop(paths[0]);
    await pumpUntilFound(tester, find.text('first.vi'));
    for (final (tab, view) in [
      ('Front Panel', find.byType(FrontPanelView)),
      ('Block Diagram', find.byType(ViDiagramView)),
      ('Types', find.byType(ViTypesView)),
      ('Oracle', find.byType(BdOracleView)),
    ]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      final before = tester.state(view);
      drop(paths[1]);
      await pumpUntilFound(tester, find.text('second.vi'));
      await tester.pumpAndSettle();
      expect(
        identical(before, tester.state(view)),
        isFalse,
        reason: '$tab kept its state across a drop',
      );
      drop(paths[2]);
      await pumpUntilFound(tester, find.text('third.vi'));
      await tester.pumpAndSettle();
    }
  });
}
