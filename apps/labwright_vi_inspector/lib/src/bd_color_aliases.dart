/// Colors that LabVIEW renders have drawn differently across versions and platforms while
/// meaning the same thing. The inspector paints each alias's [canonical] color; the
/// comparison tooling treats every member of an alias as that one color, so a render and a
/// reference agree on a pixel exactly or not at all, never within a tolerance.
enum BdColorAlias {
  /// Floating-point wires and terminals: 0xFF7F00, 0xFF6600 in a few renders, 0xFF7B00 in the 2011 and 2015 renders
  /// of two sources.
  floatOrange(0xFF7F00, {0xFF6600, 0xFF7B00}),

  /// Boolean wires and terminals: 0x007F00, 0x006600 in a few renders, 0x007B00 in the 2011
  /// and 2015 renders of two sources.
  booleanGreen(0x007F00, {0x006600, 0x007B00}),

  /// Error cluster wires and the olive of error terminals: 0x7F7F00 or 0x666600.
  errorOlive(0x7F7F00, {0x666600}),

  /// Variant wires and terminals: 0x660066 or 0x7F007F.
  variantPurple(0x660066, {0x7F007F}),

  /// Refnum wires and terminals: 0x007F7F or 0x006666, 0x007B7B in the 2011 and 2015 renders of two sources.
  refnumTeal(0x007F7F, {0x006666, 0x007B7B}),

  /// The while loop's band gray: 0x7F7F7F or 0x777777, 0x7B7B7B in the 2011 and 2015 renders of two sources.
  whileBandGray(0x7F7F7F, {0x777777, 0x7B7B7B}),

  /// The error case's field green: 0xB2FFB2 or 0x99FF99.
  errorCaseGreen(0xB2FFB2, {0x99FF99}),

  /// The sequence structure's band and the diagram's alignment grid: 0xE2E2E2 or 0xDDDDDD.
  sequenceGray(0xE2E2E2, {0xDDDDDD}),

  /// A free label's yellow backing and a primitive icon's fill: 0xFFFFCC, 0xFFFFD7, or 0xFFFFCE
  /// in renders from 2011 to 2018 of several sources.
  labelBacking(0xFFFFCC, {0xFFFFD7, 0xFFFFCE}),

  /// The lighter tones of a terminal's picture, 3 and 7 tenths of the way from its type's color to white: on the
  /// colors of the 0x7F set, or on the 0x66 set at the steps of 0x33 that some renders draw.
  integerMid(0x4C4CFF, {0x3333FF}),
  integerLight(0xB2B2FF, {0x9999FF}),
  stringMid(0xFF4CFF, {0xFF33FF}),
  stringLight(0xFFB2FF, {0xFF99FF}),
  booleanMid(0x4CA54C, {0x339933}),
  booleanLight(0xB2D8B2, {0x99CC99}),
  refnumMid(0x4CA5A5, {0x339999}),
  refnumLight(0xB2D8D8, {0x99CCCC}),
  errorMid(0xA5A54C, {0x999933}),
  errorLight(0xD8D8B2, {0xCCCC99}),
  variantMid(0xA54CA5, {0x993399}),
  variantLight(0xD8B2D8, {0xCC99CC}),

  /// The ink of a node's frame and icon: black through 2015, 0x4C4C3D from 2016 to 2020 and
  /// from 2024 on, 0x444444 in the 2021 renders of one source and 0x474747 in other 2021
  /// renders.
  nodeInk(0x000000, {0x444444, 0x474747, 0x4C4C3D});

  const BdColorAlias(this.canonical, this.variants);

  /// The color the inspector paints, as 0xRRGGBB.
  final int canonical;

  /// The other colors references draw it with, as 0xRRGGBB.
  final Set<int> variants;

  static final Map<int, int> _canonicalByVariant = {
    for (final alias in values)
      for (final variant in alias.variants) variant: alias.canonical,
  };

  /// [rgb] (0xRRGGBB) with any alias variant replaced by its canonical color.
  static int canonicalRgb(int rgb) => _canonicalByVariant[rgb] ?? rgb;

  /// Whether two 0xRRGGBB colors are the same color once aliased, or one is the other under the translucent tint.
  static bool sameColor(int a, int b) =>
      a == b ||
      canonicalRgb(a) == canonicalRgb(b) ||
      tinted(a) == b ||
      tinted(b) == a;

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
