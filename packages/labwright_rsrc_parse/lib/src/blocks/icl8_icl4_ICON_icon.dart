import 'dart:typed_data';

import '../doc/vi_doc.dart' show ViSection;
import '../generated/block_views.dart';
import '../generated/catalogue.dart';

/// The three bitmap layouts, by bits per pixel.
enum LegacyIconDepth {
  /// `ICON`: 1 bit per pixel, 128 bytes.
  mono(1, BlockTag.icon, 128),

  /// `icl4`: 4 bits per pixel, 512 bytes.
  fourBit(4, BlockTag.icl4, 512),

  /// `icl8`: 8 bits per pixel, 1024 bytes.
  eightBit(8, BlockTag.icl8, 1024);

  const LegacyIconDepth(this.bits, this.blockTag, this.byteLength);

  final int bits;

  final BlockTag blockTag;

  final int byteLength;

  /// The section tag that stores this layout.
  String get tag => blockTag.tag;

  static LegacyIconDepth? forTag(String tag) {
    for (final depth in values) {
      if (depth.tag == tag) return depth;
    }
    return null;
  }

  ViLegacyIcon decode(Uint8List bytes) => switch (this) {
    LegacyIconDepth.mono => ViIcon1(bytes),
    LegacyIconDepth.fourBit => ViIcon4(bytes),
    LegacyIconDepth.eightBit => ViIcon8(bytes),
  };
}

extension ViLegacyIconPixels on ViLegacyIcon {
  static const int width = 32;

  static const int height = 32;

  LegacyIconDepth get depth => switch (this) {
    ViIcon1() => LegacyIconDepth.mono,
    ViIcon4() => LegacyIconDepth.fourBit,
    ViIcon8() => LegacyIconDepth.eightBit,
  };

  /// The palette index of the pixel at column [x], row [y].
  int pixelAt(int x, int y) {
    final pixel = y * width + x;
    return switch (this) {
      ViIcon8() => view.getUint8(pixel),
      ViIcon4() => (pixel & 1) == 0 ? view.getUint8(pixel >> 1) >> 4 : view.getUint8(pixel >> 1) & 0x0f,
      ViIcon1() => (view.getUint8(pixel >> 3) >> (7 - (pixel & 7))) & 1,
    };
  }

  /// The pixel at column [x], row [y] as `0xAARRGGBB` in the Mac system palette.
  int argbAt(int x, int y) => macIconArgb(depth, pixelAt(x, y));

  /// Whether every pixel carries the same palette index in both bitmaps, whatever their depths.
  bool sameGrid(ViLegacyIcon other) {
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (pixelAt(x, y) != other.pixelAt(x, y)) return false;
      }
    }
    return true;
  }
}

/// The deepest icon among [sections]: `icl8`, else `icl4`, else `ICON`; null without any.
ViLegacyIcon? legacyIconFromSections(Iterable<ViSection> sections) {
  ViSection? best;
  var bits = 0;
  for (final section in sections) {
    final depth = LegacyIconDepth.forTag(section.tag);
    if (depth == null || section.stored.length != depth.byteLength || depth.bits <= bits) continue;
    best = section;
    bits = depth.bits;
  }
  return best == null ? null : ViLegacyIcon.ofSection(best);
}

/// The Mac system palette entry for [index] at [depth], as `0xAARRGGBB`.
int macIconArgb(LegacyIconDepth depth, int index) => switch (depth) {
  LegacyIconDepth.mono => (index & 1) != 0 ? 0xFF000000 : 0xFFFFFFFF,
  LegacyIconDepth.fourBit => _mac4Bit[index & 0x0f],
  LegacyIconDepth.eightBit => _mac8Bit[index & 0xff],
};

const List<int> _mac4Bit = <int>[
  0xFFFFFFFF,
  0xFFFCF305,
  0xFFFF6402,
  0xFFDD0806,
  0xFFF20884,
  0xFF4600A5,
  0xFF0000D4,
  0xFF02ABEA,
  0xFF1FB714,
  0xFF006411,
  0xFF562C05,
  0xFF90713A,
  0xFFC0C0C0,
  0xFF808080,
  0xFF404040,
  0xFF000000,
];

final List<int> _mac8Bit = _buildMac8Bit();

List<int> _buildMac8Bit() {
  final table = List<int>.filled(256, 0xFF000000);
  const step = <int>[255, 204, 153, 102, 51, 0];
  for (var x = 0; x < 215; x++) {
    final r = step[x ~/ 36];
    final g = step[(x ~/ 6) % 6];
    final b = step[x % 6];
    table[x] = 0xFF000000 | (r << 16) | (g << 8) | b;
  }
  const ramp = <int>[238, 221, 187, 170, 136, 119, 85, 68, 34, 17];
  for (var i = 0; i < ramp.length; i++) {
    final v = ramp[i];
    table[215 + i] = 0xFF000000 | (v << 16);
    table[225 + i] = 0xFF000000 | (v << 8);
    table[235 + i] = 0xFF000000 | v;
    table[245 + i] = 0xFF000000 | (v << 16) | (v << 8) | v;
  }
  table[255] = 0xFF000000;
  return table;
}
