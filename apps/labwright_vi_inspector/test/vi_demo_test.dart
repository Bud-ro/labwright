import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/demo_vi.dart';
import 'package:labwright_vi_inspector/src/vi_demo.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/vi_overview.dart';

void main() {
  test('the demo VI opens as a VI with a panel and a diagram', () {
    final load = openVi(kDemoVi, LwDocSource.rsrc);
    expect(load.isOk, isTrue);
    final file = load.document!;
    addTearDown(file.release);
    final overview = ViOverview.of(file.doc, DiagramScene.of(file));
    expect(overview.name, 'demo.vi');
    expect(overview.kind, LwDocKind.vi);
    expect(overview.hasFrontPanel, isTrue);
    expect(overview.hasBlockDiagram, isTrue);
    expect(file.doc.undecoded, isEmpty);
  });

  test(
    'openViInBackground opens the demo VI and reports junk as openVi does',
    () async {
      final load = await openViInBackground(kDemoVi, LwDocSource.rsrc);
      addTearDown(load.document!.release);
      expect(load.document!.doc.vi!.name, 'demo.vi');
      final junk = await openViInBackground(Uint8List(64), LwDocSource.rsrc);
      expect(junk.error, openVi(Uint8List(64), LwDocSource.rsrc).error);
    },
  );

  test('openVi reports a friendly error on non-VI bytes (never throws)', () {
    final load = openVi(
      Uint8List.fromList(List.filled(64, 0)),
      LwDocSource.rsrc,
    );
    expect(load.isOk, isFalse);
    expect(load.error, isNotNull);
  });

  test('openVi is total over arbitrary junk — the importer never throws', () {
    final rng = Random(2);
    for (var i = 0; i < 5000; i++) {
      final n = rng.nextInt(1024);
      final b = Uint8List.fromList([
        for (var j = 0; j < n; j++) rng.nextInt(256),
      ]);
      final load = openVi(b, i.isEven ? LwDocSource.rsrc : LwDocSource.snippet);
      expect(load.isOk || load.error != null, isTrue);
    }
  });
}
