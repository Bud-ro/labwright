import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart' show LwIconDepth;
import 'package:labwright_vi_inspector/src/span_annotations.dart';
import 'package:labwright_vi_inspector/src/vi_icon.dart';

ViIcon _ringIcon({bool gap = false}) {
  const dim = ViIcon.width;
  final bytes = Uint8List(dim * dim);
  for (var i = 0; i < dim; i++) {
    bytes[i] = bytes[(dim - 1) * dim + i] = bytes[i * dim] =
        bytes[i * dim + dim - 1] = 0xff;
  }
  for (final corner in [0, dim - 1, (dim - 1) * dim, dim * dim - 1]) {
    bytes[corner] = 0;
  }
  if (gap) bytes[16 * dim] = 0;
  return ViIcon(LwIconDepth.eight, bytes);
}

void main() {
  test(
    'white reachable from the edge is transparent, enclosed white is not',
    () {
      final transparent = legacyIconTransparency(_ringIcon());
      expect(transparent[0], isTrue);
      expect(transparent[ViIcon.width - 1], isTrue);
      expect(transparent[16 * ViIcon.width + 16], isFalse);
      expect(transparent.where((t) => t).length, 4);
    },
  );

  test('a gap in the ring lets the transparency reach the interior', () {
    final transparent = legacyIconTransparency(_ringIcon(gap: true));
    expect(transparent[16 * ViIcon.width + 16], isTrue);
    expect(transparent[16 * ViIcon.width + 1], isTrue);
  });

  test('a fully drawn icon has no transparent pixel', () {
    final bytes = Uint8List(ViIcon.width * ViIcon.height)
      ..fillRange(0, ViIcon.width * ViIcon.height, 0xff);
    expect(
      legacyIconTransparency(ViIcon(LwIconDepth.eight, bytes)).any((t) => t),
      isFalse,
    );
  });
}
