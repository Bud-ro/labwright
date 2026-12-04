import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'library_gaps.dart';
import 'mac_palette.dart';
import 'rsrc_facts.dart';

final class ViIcon {
  ViIcon(this.depth, this.indices, {this.tag = ''});

  static const int width = 32;
  static const int height = 32;

  final IconDepth depth;
  final Uint8List indices;
  final String tag;

  int pixelAt(int x, int y) => indices[y * width + x];

  int argbAt(int x, int y) => macIconArgb(depth, pixelAt(x, y));

  bool sameGrid(ViIcon other) {
    for (var i = 0; i < indices.length; i++) {
      if (indices[i] != other.indices[i]) return false;
    }
    return true;
  }
}

ViIcon? iconAt(RsrcDocument doc, int row) {
  final depth = IconDepth.ofBits(doc.icons.bits(row));
  if (depth == null) return null;
  return ViIcon(
    depth,
    iconIndices(doc, row),
    tag: doc.sectionTag(doc.icons.section(row)),
  );
}

List<ViIcon> iconsOf(RsrcDocument doc) => [
  for (var i = 0; i < doc.icons.length; i++)
    if (iconAt(doc, i) case final icon?) icon,
]..sort((a, b) => b.depth.bits.compareTo(a.depth.bits));

ViIcon? bestIcon(RsrcDocument doc) => iconsOf(doc).firstOrNull;
