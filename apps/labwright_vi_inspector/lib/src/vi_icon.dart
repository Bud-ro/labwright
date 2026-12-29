import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'mac_palette.dart';

final class ViIcon {
  ViIcon(this.depth, this.indices);

  ViIcon.of(LwIcon icon)
    : this(
        IconDepth.ofBits(icon.depth.value)!,
        Uint8List.fromList(icon.pixels),
      );

  static const int width = 32;
  static const int height = 32;

  final IconDepth depth;
  final Uint8List indices;

  int pixelAt(int x, int y) => indices[y * width + x];

  int argbAt(int x, int y) => macIconArgb(depth, pixelAt(x, y));

  bool sameGrid(ViIcon other) {
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] != other.indices[i]) return false;
    }
    return true;
  }
}

List<ViIcon> iconsOf(LwDoc doc) => [
  for (final icon in doc.icons.reversed) ViIcon.of(icon),
];
