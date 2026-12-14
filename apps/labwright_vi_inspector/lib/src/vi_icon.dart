import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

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

const int _bitsPerByte = 8;

Uint8List iconIndices(RsrcDocument doc, int icon) {
  final bits = doc.icons.depth(icon);
  final packed = doc.bytes(doc.icons.pixels(icon));
  final out = Uint8List(ViIcon.width * ViIcon.height);
  final perByte = _bitsPerByte ~/ bits;
  final mask = (1 << bits) - 1;
  for (var p = 0; p < out.length && p ~/ perByte < packed.length; p++) {
    final shift = _bitsPerByte - bits * (p % perByte + 1);
    out[p] = packed[p ~/ perByte] >> shift & mask;
  }
  return out;
}

ViIcon? iconAt(RsrcDocument doc, int row) {
  final depth = IconDepth.ofBits(doc.icons.depth(row));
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
