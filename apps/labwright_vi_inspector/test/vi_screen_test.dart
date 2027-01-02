import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/bd_oracle.dart';
import 'package:labwright_vi_inspector/src/diagram_view.dart';
import 'package:labwright_vi_inspector/src/front_panel_view.dart';
import 'package:labwright_vi_inspector/src/subvi_icon_resolver.dart';
import 'package:labwright_vi_inspector/src/types_view.dart';
import 'package:labwright_vi_inspector/src/vi_screen.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1400, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: home));
}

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
    expect(find.byKey(const Key('copy-path')), findsOneWidget);
  });

  testWidgets(
    'the Coverage tab says every resource of the demo VI is decoded',
    (tester) async {
      await _pump(tester, ViInspectorScreen());
      await tester.tap(find.byKey(const Key('demo')));
      await pumpUntilFound(tester, find.text('Coverage'));
      await tester.tap(find.text('Coverage'));
      await tester.pumpAndSettle();
      expect(find.text('Not yet decoded'), findsOneWidget);
      expect(
        find.text('Every resource of this file is decoded.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('the Hex tab dumps the file the demo VI was read from', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    await tester.tap(find.byKey(const Key('demo')));
    await pumpUntilFound(tester, find.text('Hex'));
    await tester.tap(find.text('Hex'));
    await tester.pumpAndSettle();
    expect(find.textContaining('00000000  52 53 52 43 0d 0a'), findsOneWidget);
  });

  testWidgets('shows the version and the window title', (tester) async {
    await _pump(
      tester,
      ViInspectorScreen(
        initialBytes: rsrcImage([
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
          ], id: 4),
          FixtureSection('TITL', pascal('My Example')),
          FixtureSection('FPHb', heapBody(const [])),
        ]),
        initialSource: 'test',
      ),
    );
    expect(find.text('LabVIEW version'), findsOneWidget);
    expect(find.text('10.0'), findsOneWidget);
    expect(find.text('My Example'), findsOneWidget);
  });

  testWidgets('surfaces the owning library (LIBN)', (tester) async {
    await _pump(
      tester,
      ViInspectorScreen(
        initialBytes: rsrcImage([
          FixtureSection('LVSR', Uint8List(96), name: 'Library Member.vi'),
          FixtureSection('LIBN', [0, 0, 0, 1, ...pascal('MQTT Server.lvlib')]),
        ]),
        initialSource: 'test',
      ),
    );
    expect(find.text('Owning library'), findsOneWidget);
    expect(find.text('MQTT Server.lvlib'), findsOneWidget);
  });

  testWidgets('tapping an embedded file opens it in the inspector', (
    tester,
  ) async {
    await _pump(
      tester,
      ViInspectorScreen(
        initialBytes: rsrcImage([
          FixtureSection('LVSR', Uint8List(96), name: 'Outer.vi'),
          FixtureSection('VINS', demoViImage(name: 'NestedDemo.vi'), id: 1),
        ]),
        initialSource: 'test',
      ),
    );
    expect(find.text('Embedded VIs (1)'), findsOneWidget);
    expect(find.text('Outer.vi'), findsOneWidget);

    await tester.tap(find.text('NestedDemo.vi'));
    for (
      var i = 0;
      i < 500 && find.text('Outer.vi').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('Outer.vi'), findsNothing);
    expect(find.text('NestedDemo.vi'), findsWidgets);
  });

  testWidgets('dropping a VI-snippet PNG loads its embedded VI + Oracle tab', (
    tester,
  ) async {
    await _pump(tester, ViInspectorScreen());
    final dir = _searchedAlone('snippet_test');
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
    final dir = _searchedAlone('snippet_reload');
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

Directory _searchedAlone(String prefix) {
  final root = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() => root.deleteSync(recursive: true));
  var dir = root;
  for (var up = 0; up < kSubViLevelsUp; up++) {
    dir = Directory('${dir.path}/$up')..createSync();
  }
  return dir;
}
