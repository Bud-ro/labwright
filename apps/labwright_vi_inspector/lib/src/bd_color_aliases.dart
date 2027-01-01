/// Colors that LabVIEW renders have drawn differently across versions and platforms while
/// meaning the same thing. The inspector paints each alias's [canonical] color; the
/// comparison tooling treats every member of an alias, and the canonical color under the
/// 8-bit and the 5-bit quantization, as that one color, so a render and a reference agree on
/// a pixel exactly or not at all, never within a tolerance.
enum BdColorAlias {
  /// Floating-point wires and terminals: 0xFF7F00, 0xFF6600 in a few renders, 0xFF7B00 in the 2011 and 2015 renders
  /// of two sources.
  floatOrange(0xFF7F00, {}),

  /// Boolean wires and terminals: 0x007F00, 0x006600 in a few renders, 0x007B00 in the 2011
  /// and 2015 renders of two sources.
  booleanGreen(0x007F00, {}),

  /// Error cluster wires and the olive of error terminals: 0x7F7F00 or 0x666600.
  errorOlive(0x7F7F00, {}),

  /// Variant wires and terminals: 0x660066 or 0x7F007F.
  variantPurple(0x660066, {0x7F007F}),

  /// Refnum wires and terminals: 0x007F7F or 0x006666, 0x007B7B in the 2011 and 2015 renders of two sources.
  refnumTeal(0x007F7F, {}),

  /// The outer lines of the wire of a typed refnum.
  refnumShellTeal(0x00A0A0, {}),

  /// The tan strip of a property or invoke node of some items.
  stripTan(0xD1BB80, {}),

  /// The while loop's band gray: 0x7F7F7F or 0x777777, 0x7B7B7B in the 2011 and 2015 renders of two sources.
  whileBandGray(0x7F7F7F, {}),

  /// The error case's field green: 0xB2FFB2 or 0x99FF99.
  errorCaseGreen(0xB2FFB2, {}),

  /// The sequence structure's band and the diagram's alignment grid: 0xE2E2E2 or 0xDDDDDD.
  sequenceGray(0xE2E2E2, {}),

  /// A free label's yellow backing and a primitive icon's fill: 0xFFFFCC, 0xFFFFD7, or 0xFFFFCE
  /// in renders from 2011 to 2018 of several sources.
  labelBacking(0xFFFFCC, {0xFFFFD7}),

  eventField(0xFFFFE5, {}),
  eventStripe(0xD8D8C2, {}),
  sequenceFrameGray(0xB3B3B3, {}),

  /// The lighter tones of a terminal's picture, 3 and 7 tenths of the way from its type's color to white: on the
  /// colors of the 0x7F set, or on the 0x66 set at the steps of 0x33 that some renders draw; or 2 and 8 tenths of
  /// the way on the 0x7F set, as other renders draw them; or a step off in one or two channels, as yet other renders
  /// round them.
  integerMid(0x4C4CFF, {0x3232FF, 0x4B4BFF}),
  integerLight(0xB2B2FF, {0xCBCBFF}),
  stringMid(0xFF4CFF, {0xFF32FF, 0xFF4BFF}),
  stringLight(0xFFB2FF, {0xFFCBFF}),
  booleanMid(0x4CA54C, {0x329832, 0x4BA44B}),
  booleanLight(0xB2D8B2, {0xCBE5CB, 0xB2D9B2}),
  refnumMid(0x4CA5A5, {0x329898, 0x4BA4A4}),
  refnumLight(0xB2D8D8, {0xCBE5E5, 0xB2D9D9}),
  errorMid(0xA5A54C, {0x989832, 0xA4A44B}),
  errorLight(0xD8D8B2, {0xE5E5CB, 0xD9D9B2}),
  variantMid(0xA54CA5, {0x983298, 0xA44BA4}),
  variantLight(0xD8B2D8, {0xE5CBE5, 0xD9B2D9}),
  floatMid(0xFFA54C, {0xFF9832, 0xFFA44B}),
  floatLight(0xFFD8B2, {0xFFE5CB, 0xFFD9B2}),
  numericClusterMid(0xB7704C, {0xB76F4C, 0xB7704B, 0xB8704C}),
  numericClusterLight(0xE0C1B2, {0xE0C2B2}),

  /// The ink of a node's frame and icon: black through 2015, 0x4C4C3D from 2016 to 2020 and
  /// from 2024 on, 0x444444 in the 2021 renders of one source and 0x474747 in other 2021
  /// renders.
  nodeInk(0x000000, {0x444444, 0x474747, 0x4C4C3D});

  const BdColorAlias(this.canonical, this.variants);

  /// The color the inspector paints, as 0xRRGGBB.
  final int canonical;

  /// The other colors references draw it with, as 0xRRGGBB.
  final Set<int> variants;

  static final Set<int> _canonicals = {for (final a in values) a.canonical};

  static final Map<int, int> _canonicalByVariant = {
    for (final alias in values) ...{
      for (final q in [
        quantized8(alias.canonical),
        quantized555(alias.canonical),
      ])
        if (!_canonicals.contains(q)) q: alias.canonical,
      for (final variant in alias.variants) variant: alias.canonical,
    },
  };

  static bool _quantizes(int canonical, int rgb) =>
      _canonicals.contains(canonical) &&
      (quantized8(canonical) == rgb || quantized555(canonical) == rgb);

  /// [rgb] (0xRRGGBB) with any alias variant replaced by its canonical color.
  static int canonicalRgb(int rgb) => _canonicalByVariant[rgb] ?? rgb;

  /// Whether two 0xRRGGBB colors are the same color once aliased, or one is the other under the translucent tint.
  static bool sameColor(int a, int b) =>
      a == b ||
      canonicalRgb(a) == canonicalRgb(b) ||
      _quantizes(a, b) ||
      _quantizes(b, a) ||
      tinted(a) == b ||
      tinted(b) == a;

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

/// Whether a reference pixel [labview] agrees with the pixel [ours] painted there, under the aliases or under one of
/// [sets], the color sets the picture draws in.
bool sameInSets(int labview, int ours, Iterable<BdColorSet> sets) =>
    BdColorAlias.sameColor(labview, ours) ||
    sets.any((s) => s.same(labview, ours));

/// Whether a reference pixel [labview] of the picture of a control on a terminal shown as its icon agrees with the
/// pixel [ours] painted there, under the aliases, one of [sets], or as a render made at 5 bits a channel draws it.
bool sameInControlPicture(int labview, int ours, Iterable<BdColorSet> sets) =>
    sameInSets(labview, ours, sets) ||
    BdColorAlias.quantized555(ours) == labview;

/// The canonical colors of wire ink in the snippet references, as 0xRRGGBB; a reference
/// pixel is wire ink when its [BdColorAlias.canonicalRgb] is one of these.
const Set<int> kWireInkPalette = {
  0xFF00FF,
  0x007F7F,
  0x0000FF,
  0x007F00,
  0x7F7F00,
  0xFFFF00,
  0xFF7F00,
  0x660066,
};

/// Whether a reference pixel of color [rgb] (0xRRGGBB) is wire ink.
bool isWireInk(int rgb) =>
    kWireInkPalette.contains(BdColorAlias.canonicalRgb(rgb));

/// The red of a coercion dot, which LabVIEW draws over a terminal whose wire it converts to
/// the terminal's type.
const int kCoercionDotRgb = 0xFF0000;

/// Whether a reference pixel of color [rgb] (0xRRGGBB) is drawn over a node rather than being
/// part of it: wire ink or a coercion dot.
bool isOverlayInk(int rgb) => isWireInk(rgb) || rgb == kCoercionDotRgb;
