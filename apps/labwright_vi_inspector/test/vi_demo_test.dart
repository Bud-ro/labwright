import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/demo_vi.dart';
import 'package:labwright_vi_inspector/src/vi_demo.dart';
import 'package:labwright_vi_inspector/src/vi_overview.dart';

void main() {
  test('the demo VI opens as a VI with a panel and a diagram', () {
    final load = openVi(kDemoVi);
    expect(load.isOk, isTrue);
    final overview = ViOverview.of(load.document!);
    expect(overview.name, 'demo.vi');
    expect(overview.kind, 'LVIN');
    expect(overview.hasBlockDiagram, isTrue);
    expect(overview.hasFrontPanel, isTrue);
    expect(
      overview.tags,
      containsAll(<String>['BDHb', 'FPHb', 'CONP', 'LIvi']),
    );
  });

  test('openVi reports a friendly error on non-VI bytes (never throws)', () {
    final load = openVi(Uint8List.fromList(List.filled(64, 0)));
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
      final load = openVi(b);
      expect(load.isOk || load.error != null, isTrue);
    }
  });
}
