import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

final class ViIcon {
  ViIcon(this.depth, this.indices);

  ViIcon.of(LwIcon icon) : this(icon.depth, Uint8List.fromList(icon.pixels));

  static const int width = 32;
  static const int height = 32;

  final LwIconDepth depth;
  final Uint8List indices;

  int pixelAt(int x, int y) => indices[y * width + x];

  int argbAt(int x, int y) => _opaque | _palettes[depth]![pixelAt(x, y)];

  bool sameGrid(ViIcon other) {
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] != other.indices[i]) return false;
    }
    return true;
  }
}

const int _opaque = 0xFF000000;

final Map<LwIconDepth, Uint32List> _palettes = {
  for (final p in lwCatalog.iconPalettes) p.depth: p.colors,
};

List<ViIcon> iconsOf(LwDoc doc) => [
  for (final icon in doc.icons.reversed) ViIcon.of(icon),
];
