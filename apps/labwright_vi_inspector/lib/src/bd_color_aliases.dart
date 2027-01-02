import 'package:labwright_rsrc/labwright_rsrc.dart' show lwCatalog;
import 'package:material_ui/material_ui.dart' show Color;

import 'diagram_view.dart' show bdDimDisabled;

/// How a picture's pixel may show a color the library paints: as that color or another way the catalog's
/// `known_colors` gives it, dimmed alike where the viewer dims it for a disabled frame, each as the picture drew it,
/// under the 8-bit or the 5-bit quantization where the color is one of [quantized], or under the translucent tint.
abstract final class BdColors {
  /// The colors pictures show quantized to the 8-bit or the 5-bit palette, as 0xRRGGBB.
  static const Set<int> quantized = {
    0xFF7F00,
    0x007F00,
    0x7F7F00,
    0x660066,
    0x007F7F,
    0x00A0A0,
    0xD1BB80,
    0x7F7F7F,
    0xB2FFB2,
    0xE2E2E2,
    0xFFFFCC,
    0xFFFFE5,
    0xD8D8C2,
    0xB3B3B3,
    0x4C4CFF,
    0xB2B2FF,
    0xFF4CFF,
    0xFFB2FF,
    0x4CA54C,
    0xB2D8B2,
    0x4CA5A5,
    0xB2D8D8,
    0xA5A54C,
    0xD8D8B2,
    0xA54CA5,
    0xD8B2D8,
    0xFFA54C,
    0xFFD8B2,
    0xB7704C,
    0xE0C1B2,
    0x000000,
  };

  static final Map<int, List<int>> _known = () {
    final out = <int, List<int>>{};
    for (final k in lwCatalog.knownColors) {
      (out[k.color] ??= []).addAll(k.drawn);
      (out[_dimmed(k.color)] ??= []).addAll(k.drawn.map(_dimmed));
    }
    return out;
  }();

  /// The other colors pictures are known to draw in where [painted] (0xRRGGBB) is painted.
  static List<int> drawnFor(int painted) => _known[painted] ?? const [];

  static int _dimmed(int rgb) =>
      bdDimDisabled(Color(0xFF000000 | rgb)).toARGB32() & 0xFFFFFF;

  static final Map<int, int> _quantizedOf = {
    for (final c in quantized) ...{
      for (final q in [quantized8(c), quantized555(c)])
        if (!quantized.contains(q)) q: c,
    },
  };

  static final Map<int, int> _paintedOf = () {
    final out = {..._quantizedOf, for (final c in kWireInkPalette) c: c};
    for (final k in lwCatalog.knownColors) {
      final to = out[k.color] ?? k.color;
      for (final d in k.drawn) {
        if (d != to) out.putIfAbsent(d, () => to);
      }
    }
    return out;
  }();

  /// The color the library paints that pictures also draw black: the ink of the border of a node.
  static final int nodeInk = canonicalRgb(0x000000);

  /// [rgb] (0xRRGGBB) as the color the library paints that it shows in another known way or quantized, or itself.
  static int canonicalRgb(int rgb) => _paintedOf[rgb] ?? rgb;

  /// Whether a picture's pixel [picture] shows the color [painted], both 0xRRGGBB.
  static bool sameColor(int picture, int painted) =>
      _captured(picture, painted) ||
      (_known[painted]?.any((c) => _captured(picture, c)) ?? false);

  static bool _captured(int a, int b) =>
      a == b ||
      (_quantizedOf[a] ?? a) == (_quantizedOf[b] ?? b) ||
      _quantizes(a, b) ||
      _quantizes(b, a) ||
      tinted(a) == b ||
      tinted(b) == a;

  static bool _quantizes(int color, int rgb) =>
      quantized.contains(color) &&
      (quantized8(color) == rgb || quantized555(color) == rgb);

  static int quantized8(int rgb) {
    final r = rgb >> 16 & 0xff, g = rgb >> 8 & 0xff, b = rgb & 0xff;
    if (r == g && g == b) {
      final v = (r / _grayStep).round() * _grayStep;
      return v << 16 | v << 8 | v;
    }
    int step(int v) => (v / _cubeStep).round() * _cubeStep;
    return step(r) << 16 | step(g) << 8 | step(b);
  }

  static int quantized555(int rgb) {
    int channel(int shift) {
      final v = (rgb >> shift & 0xff) >> _droppedBits;
      return (v << _droppedBits | v >> (_keptBits - _droppedBits)) << shift;
    }

    return channel(16) | channel(8) | channel(0);
  }

  static const _grayStep = 0x11;
  static const _cubeStep = 0x33;
  static const _keptBits = 5;
  static const _droppedBits = 3;

  static int tinted(int rgb) {
    int channel(int shift, int lift) =>
        (((rgb >> shift & 0xff) * _tintScale / 0xff).round() + lift) << shift;
    return channel(16, _tintLift) |
        channel(8, _tintLift) |
        channel(0, _tintLiftBlue);
  }

  static const _tintScale = 217;
  static const _tintLift = 28;
  static const _tintLiftBlue = 35;
}

/// A set of colors some renders draw in place of the painted ones, as a map from the color painted to the color drawn;
/// a picture draws in a set when most of its pixels painted in a color of the map are drawn so.
enum BdColorSet {
  /// The blue, green, pink and orange of types and their lighter tones, 3 and 7 tenths of the way to white, drawn as
  /// the tones of 0x4192F6, 0x0D770D, 0xF017F0 and 0xF59433 on wires, tunnels, shift registers, terminals and numeric
  /// constants; boolean and string constants and element cells keep the painted colors.
  softened({
    0x0000FF: 0x4192F6,
    0x4C4CFF: 0x7AB2F8,
    0xB2B2FF: 0xC6DEFC,
    0x007F00: 0x0D770D,
    0x4CA54C: 0x55A055,
    0xB2D8B2: 0xB6D6B6,
    0xFF00FF: 0xF017F0,
    0xFF4CFF: 0xF45CF4,
    0xFFB2FF: 0xFAB9FA,
    0xFF7F00: 0xF59433,
  }),

  /// The light gray of the picture of a control on a terminal shown as its icon, drawn a step darker.
  darkerGray({0xE2E2E2: 0xB3B3B3}),

  /// The middle gray of decorations and glyphs, drawn a step darker.
  darkerMiddleGray({0xB3B3B3: 0xAAAAAA});

  const BdColorSet(this.drawn);

  /// The color drawn for each color painted, as 0xRRGGBB.
  final Map<int, int> drawn;

  /// Whether a reference pixel [labview] agrees with the pixel [ours] painted there under this set.
  bool same(int labview, int ours) => drawn[ours] == labview;
}

/// Whether a reference pixel [labview] agrees with the pixel [ours] painted there, as [BdColors.sameColor] tells or
/// under one of [sets], the color sets the picture draws in, of the color painted or another it is known to be drawn in.
bool sameInSets(int labview, int ours, Iterable<BdColorSet> sets) =>
    BdColors.sameColor(labview, ours) ||
    sets.any(
      (s) =>
          s.same(labview, ours) ||
          BdColors.drawnFor(ours).any((c) => s.same(labview, c)),
    );

/// Whether a reference pixel [labview] of the picture of a control on a terminal shown as its icon agrees with the
/// pixel [ours] painted there, as [sameInSets] tells, or as a render made at 5 bits a channel draws it.
bool sameInControlPicture(int labview, int ours, Iterable<BdColorSet> sets) =>
    sameInSets(labview, ours, sets) || BdColors.quantized555(ours) == labview;

/// The colors of wire ink in the snippet references, as 0xRRGGBB; a reference pixel is wire ink when its
/// [BdColors.canonicalRgb] is one of these.
const Set<int> kWireInkPalette = {
  0xFF00FF,
  0x007F7F,
  0x0000FF,
  0x007F00,
  0x7F7F00,
  0xFFFF00,
  0xFF7F00,
  0x7F007F,
};

/// Whether a reference pixel of color [rgb] (0xRRGGBB) is wire ink.
bool isWireInk(int rgb) => kWireInkPalette.contains(BdColors.canonicalRgb(rgb));

/// The red of a coercion dot, which LabVIEW draws over a terminal whose wire it converts to
/// the terminal's type.
const int kCoercionDotRgb = 0xFF0000;

/// Whether a reference pixel of color [rgb] (0xRRGGBB) is drawn over a node rather than being
/// part of it: wire ink or a coercion dot.
bool isOverlayInk(int rgb) => isWireInk(rgb) || rgb == kCoercionDotRgb;
