import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show
        LwColor,
        LwColorKind,
        LwInk,
        LwObjectClass,
        LwImageForm,
        LwObject,
        LwPaint,
        LwPaintFlags,
        LwPaintPart,
        LwTerminalHolderRole,
        LwTypeCode,
        lwCatalog;
import 'package:material_ui/material_ui.dart';

import 'bd_text_font.dart';
import 'constant_display.dart';
import 'diagram_scene.dart';
import 'wire_render.dart';
import 'generated/prim_icon_art.dart';
import 'heap_view_chrome.dart';
import 'terminal_bitmaps.dart';
import 'type_kind.dart';

import 'prim_icon_catalog.dart';
import 'prim_icon_choice.dart';
import 'scene_details.dart';
import 'prim_icon_border.dart';
import 'span_annotations.dart';
import 'subvi_icon_resolver.dart';
import 'vi_icon.dart';
import 'vi_images.dart';

class ViDiagramView extends StatefulWidget {
  const ViDiagramView({
    super.key,
    this.table,
    this.emptyHint = 'No decodable layout in this file.',
    this.subViNames = const [],
    this.viImages = const ViImages(),
    this.subViIcons = const {},
  });

  final DiagramScene? table;

  final String emptyHint;

  final List<String> subViNames;

  final ViImages viImages;

  /// The icons of the diagram's sub-VIs by file name, as [resolveSubViIcons] reads them.
  final Map<String, ViIcon> subViIcons;

  @override
  State<ViDiagramView> createState() => _ViDiagramViewState();
}

class _ViDiagramViewState extends State<ViDiagramView> {
  final _transform = TransformationController();

  double _anchorScale = 1;

  void _reanchor() {
    final scale = _transform.value.getMaxScaleOnAxis();
    if (scale / _anchorScale > 1.25 || scale / _anchorScale < 0.8) {
      setState(() => _anchorScale = scale.clamp(0.02, 16.0));
    }
  }

  SceneObject? _selected;
  Set<SceneObject> _members = const {};
  Size? _lastViewport;
  Rect? _lastContent;
  bool _fitted = false;

  bool _shelfOpen = true;

  bool _gridShown = false;

  late final Map<int, ViIcon> _subViIcons = switch (_scene) {
    final scene? => subViIconsByOid(scene.table, widget.subViIcons),
    null => const {},
  };
  Map<int, ui.Image> _xnodeFacades = const {};

  late final BdScene? _scene = switch (widget.table) {
    final table? when !table.isEmpty => BdScene(table),
    _ => null,
  };
  List<SceneObject> get _drawable => _scene?.drawable ?? const [];
  Rect get _content => _scene?.content ?? Rect.zero;
  late final Map<SceneRole, int> _counts = countBy(_drawable, (o) => o.role);

  late final _outline = sceneOutline(_drawable);

  @override
  void initState() {
    super.initState();
    if (widget.table != null) {
      xnodeFacadesOf(widget.table!).then((facades) {
        if (!mounted) {
          for (final image in facades.values) {
            image.dispose();
          }
          return;
        }
        if (facades.isNotEmpty) setState(() => _xnodeFacades = facades);
      });
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    _scene?.dispose();
    for (final image in _xnodeFacades.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_scene == null) return heapPlaceholder(widget.emptyHint);
    if (_drawable.isEmpty) {
      return heapPlaceholder('Diagram has no positioned objects.');
    }

    final content = _content;
    _lastContent = content;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heapViewToolbar(
          objectCount: _drawable.length,
          onFit: _fit,
          shelfOpen: _shelfOpen,
          onToggleShelf: () => setState(() => _shelfOpen = !_shelfOpen),
          gridShown: _gridShown,
          onToggleGrid: () => setState(() => _gridShown = !_gridShown),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _diagramStack(content, _scene.ordered)),
              if (_shelfOpen) _shelf(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shelf() => SizedBox(
    width: 250,
    child: ListView(
      padding: const EdgeInsets.only(left: 8),
      children: [
        if (!widget.viImages.isEmpty) ...[
          _ViImageStrip(widget.viImages),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in _counts.entries)
              LegendChip(
                color: _kindColor(entry.key),
                label: '${entry.key.name} ${entry.value}',
              ),
          ],
        ),
        const SizedBox(height: 8),
        _BdOutline(outline: _outline, linkedSubVis: widget.subViNames),
      ],
    ),
  );

  Widget _diagramStack(Rect content, List<SceneObject> ordered) {
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewport = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              if (viewport != _lastViewport) {
                _lastViewport = viewport;
                _fitted = false;
              }
              if (!_fitted) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
              }
              return heapCanvas(
                controller: _transform,
                onInteractionEnd: (_) => _reanchor(),
                child: Transform.scale(
                  scale: 1 / _anchorScale,
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (details) => _selectAt(
                        details.localPosition / _anchorScale,
                        ordered,
                        content,
                      ),
                      child: CustomPaint(
                        size: Size(
                          content.width * _anchorScale,
                          content.height * _anchorScale,
                        ),
                        painter: BdDiagramPainter(
                          scene: _scene!,
                          origin: content.topLeft,
                          subViIcons: _subViIcons,
                          xnodeFacades: _xnodeFacades,
                          primIcons: primIcons,
                          primIconsGray: primIconsGray,
                          iconFilterQuality: FilterQuality.low,
                          canvasScale: _anchorScale,
                          drawDotGrid: !_gridShown,
                          gridSpacing: _gridShown
                              ? widget
                                    .table
                                    ?.document
                                    ?.doc
                                    .vi
                                    ?.settings
                                    .diagramGrid
                              : null,
                        ),
                        foregroundPainter: _OverlayPainter(
                          origin: content.topLeft,
                          selected: _selected,
                          members: _members,
                          scene: _scene.table,
                          canvasScale: _anchorScale,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (_selected != null)
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: _DetailsCard(
              object: _selected!,
              members: _members,
              table: _scene!.table,
              onClose: () => setState(() {
                _selected = null;
                _members = const {};
              }),
            ),
          ),
      ],
    );
  }

  void _selectAt(Offset local, List<SceneObject> objects, Rect content) {
    final x = local.dx + content.left;
    final y = local.dy + content.top;
    final table = _scene!.table;
    SceneObject? hit;
    var bestArea = double.infinity;
    for (final drawn in objects) {
      final bounds = drawn.rect;
      var left = bounds.left, top = bounds.top;
      var right = bounds.right, bottom = bounds.bottom;
      final key = sceneIconId(drawn, scene: table);
      final art = key == null ? null : primIcons[key];
      if (art != null) {
        final stamp = primIconStampRect(
          bounds,
          art.width,
          art.height,
          key: key,
        );
        left = math.min(left, stamp.left);
        top = math.min(top, stamp.top);
        right = math.max(right, stamp.right);
        bottom = math.max(bottom, stamp.bottom);
      }
      if (x >= left && x <= right && y >= top && y <= bottom) {
        if (!sceneIconHit(drawn, x, y, scene: table)) continue;
        final area = bounds.width * bounds.height;
        if (area <= bestArea) {
          bestArea = area;
          hit = drawn;
        }
      }
    }
    setState(() {
      _selected = hit;
      _members = sceneMembersOf(table, hit);
    });
  }

  void _fit() {
    final viewport = _lastViewport;
    final content = _lastContent;
    if (viewport == null || content == null) return;
    final fit = fitTransform(viewport, content);
    if (fit == null) return;
    _transform.value = fit.transform;
    setState(() => _anchorScale = fit.scale.clamp(0.02, 16.0));
    _fitted = true;
  }
}

Color _kindColor(SceneRole role) => switch (role) {
  SceneRole.node => const Color(0xFFE8C547),
  SceneRole.terminal => const Color(0xFF5C9BD6),
  SceneRole.terminalCluster => const Color(0xFF2BB8A8),
  SceneRole.structure => const Color(0xFF9A6B2E),
  SceneRole.frame => const Color(0xFF9A6B2E),
  SceneRole.decoration => const Color(0xFFBDBDBD),
  SceneRole.wire => const Color(0xFF303030),
  SceneRole.unknown ||
  SceneRole.control ||
  SceneRole.part => const Color(0xFF9E9E9E),
};

Color _objectColor(SceneObject object) =>
    object.role == SceneRole.terminal && TypeKind.of(object).known
    ? TypeKind.of(object).swatch
    : _kindColor(object.role);

const Color kBdCanvas = Color(0xFFFFFFFF);

const Color kBdGridDot = Color(0x0C000000);

const Color kBdGridLine = Color(0xFFE2E2E2);

const Color kBdGridAxis = Color(0xFFC9C9C9);

const Color kBdSubViNodeFill = Color(0xFFECECEC);

const Color kBdPrimitiveNodeFill = Color(0xFFFBEEC2);

/// The gray of the band of a formula or script node, and how far in from its edges its interior begins.
const Color kBdTextNodeBand = Color(0xFF7F7F7F);
const double kBdTextNodeEdge = 7;

const Color kBdUnknownTerminalFill = Color(0xFFD8D8D8);

const Color kBdWireColor = Color(0xFF2B2B2B);

const Color kBdTunnelBorder = Color(0xFF444444);
const Color kBdCoercionRed = Color(0xFFFF0000);

const List<int> kBdBrokenCrossRows = [
  0x42,
  0xE7,
  0x6E,
  0x1C,
  0x38,
  0x76,
  0xE7,
  0x42,
];

const Color kBdTerminalFill = Color(0xFFFFFFCC);

typedef GlobalHatchOffset = ({int x, int y});

const GlobalHatchOffset kNoHatchOffset = (x: 0, y: 0);

const kBdStructureHatch = ['.#.#', '#.#.', '##..', '..##'];

const kBdHatchBand = 5;

const kBdErrorHatch = ['#...', '...#', '..#.', '.#..'];

/// The width of an event structure's striped band on each side, between its outer and inner black lines.
const kBdEventBand = 7;

/// An event structure's band is striped diagonally: a pixel `i` columns and `j` rows in from the structure's
/// top-left corner is a stripe where `i + j - kBdEventStripePhase` modulo [kBdEventStripePeriod] is below
/// [kBdEventStripeWidth].
const kBdEventStripePeriod = 18;
const kBdEventStripeWidth = 8;
const kBdEventStripePhase = 6;
const Color kBdEventField = Color(0xFFFFFFE5);
const Color kBdEventStripe = Color(0xFFD8D8C2);

class BdRenderStyle {
  const BdRenderStyle({
    this.whileBandGray = const Color(0xFF7F7F7F),
    this.errorCaseGreen = const Color(0xFFB2FFB2),
    this.booleanGreen = const Color(0xFF007F00),
    this.hatchOffset = kNoHatchOffset,
    this.errorHatchOffset = kNoHatchOffset,
    this.wireCycleOffset = kNoHatchOffset,
  });

  final Color whileBandGray;

  final Color errorCaseGreen;

  final Color booleanGreen;

  final GlobalHatchOffset hatchOffset;

  final GlobalHatchOffset errorHatchOffset;

  final GlobalHatchOffset wireCycleOffset;
}

const Color kBdDisabledChromeGray = Color(0xFFAAAAAA);

Color? bdDecodedColor(int? rgb) =>
    rgb == null ? null : Color(0xFF000000 | (rgb & 0xFFFFFF));

const int _disabledFloor = 153;
const int _channelMax = 255;
const int _channelMask = 0xff;
const int _redShift = 16;
const int _greenShift = 8;
const int _opaque = 0xFF000000;
const int _rgbMask = 0xFFFFFF;

final int _errorClusterRgb = lwCatalog.typeColors
    .firstWhere((row) => row.ink == LwInk.errorCluster)
    .color;

final Map<int, String> _terminalTexts = {
  for (final row in lwCatalog.typeCodes)
    if (row.terminalText.isNotEmpty) row.code.value: row.terminalText,
};

int _dimChannel(int c) => math.min(_channelMax, _disabledFloor + (c >> 1));

Color bdDimDisabled(Color color) {
  final rgb = color.toARGB32();
  return Color(
    _opaque |
        (_dimChannel((rgb >> _redShift) & _channelMask) << _redShift) |
        (_dimChannel((rgb >> _greenShift) & _channelMask) << _greenShift) |
        _dimChannel(rgb & _channelMask),
  );
}

const Color kBdBrokenWireColor = Color(0xFF000000);
const int _brokenDashCycle = 8;

const Map<WireStyle, List<int>> kBdWireStrokeCycles = {
  WireStyle.zigzag: [0x02, 0x06, 0x04, 0x06],
  WireStyle.chainLink: [0x04, 0x0e, 0x0a, 0x0e],
  WireStyle.chainLinkWide: [0x05, 0x0f, 0x0a, 0x0f],
  WireStyle.braid: [0x0a, 0x0a, 0x0e, 0x0e],
  WireStyle.braidWide: [0x09, 0x0d, 0x0f, 0x0b],
  WireStyle.braidDense: [0x0a, 0x0e],
  WireStyle.braidDenseWide: [0x0b, 0x0d],
  WireStyle.weave: [0x02, 0x0a, 0x02, 0x0e, 0x08, 0x0a, 0x08, 0x0e],
};

const Map<WireStyle, int> kBdWireCyclePhase = {
  WireStyle.zigzag: 0,
  WireStyle.chainLink: 2,
  WireStyle.braid: 0,
  WireStyle.braidWide: 1,
};

(int, int) bdWireStrokeBand(WireStyle style) => switch (style) {
  WireStyle.solid1px || WireStyle.dotted || WireStyle.broken => (0, 0),
  WireStyle.solid2px ||
  WireStyle.dottedAlternating ||
  WireStyle.zigzag => (-1, 0),
  WireStyle.hollowDouble ||
  WireStyle.chainLink ||
  WireStyle.braid ||
  WireStyle.braidDense ||
  WireStyle.weave => (-1, 1),
  WireStyle.chainLinkWide ||
  WireStyle.braidWide ||
  WireStyle.braidDenseWide => (-2, 1),
};

const Map<String, (int, int, List<String>)> kBdRadixMarkerGlyphs = {
  'x': (1, 5, ['#..#', '.##.', '.##.', '#..#']),
  'X': (1, 5, ['#..#', '.##.', '.##.', '#..#']),
  'b': (1, 3, ['#...', '#...', '###.', '#..#', '#..#', '###.']),
  'B': (1, 3, ['#...', '#...', '###.', '#..#', '#..#', '###.']),
};

String? _primDetail(SceneObject object, DiagramScene scene) {
  final key = sceneIconId(object, scene: scene) ?? sceneIconBaseKey(object);
  if (key == null) return null;
  final name = primIconName(key);
  final status = kPrimIconStatus[name];
  final iconPart =
      'icon $name${status == null ? ' (no asset)' : ' ${status.name}'}';
  if (scenePrimResId(object) case final primResId?) {
    final opPart = switch (primitiveName(primResId)) {
      null => 'primResID $primResId (uncataloged — numeric id only)',
      final op => 'primResID $primResId = $op',
    };
    return '$opPart · $iconPart';
  }
  return 'class 0x${object.classCode.toRadixString(16)} single-op identity '
      '(no primResID record — nodes of this class share one operation; a '
      'visible difference between two of them is undecoded state) · $iconPart';
}

String _iconStatusSuffix(SceneObject object, DiagramScene scene) {
  final key = sceneIconId(object, scene: scene) ?? sceneIconBaseKey(object);
  if (key == null) return '';
  final status = kPrimIconStatus[primIconName(key)];
  return status == null ? '' : ' · icon ${status.name}';
}

const kPrimIconPrescale = 4;

/// One primitive icon: its pixels, the measurements the painters take from them, its [image]
/// and that image drawn at [kPrimIconPrescale] as [sharp].
class PrimIconArt {
  PrimIconArt({
    required this.width,
    required this.height,
    required this.rgba,
    required this.alpha,
    required this.cornerAa,
    required this.inkBounds,
    required this.image,
    required this.sharp,
  }) : border = primIconBorderMask(alpha, width, height);

  final int width;

  final int height;

  final Uint8List rgba;

  final Uint8List alpha;

  /// 1 for each opaque pixel on the art's outline, see [primIconBorderMask].
  final Uint8List border;

  final Set<int> cornerAa;

  final ui.Rect? inkBounds;

  final ui.Image image;

  final ui.Image sharp;
}

/// The primitive icons by icon key, filled once by [loadPrimIcons] before the first frame.
final Map<int, PrimIconArt> primIcons = {};

/// The disabled-structure variants of [primIcons], grayed through [_grayDisabledColor].
final Map<int, PrimIconArt> primIconsGray = {};

/// The LabVIEW generations of each icon key that has several: the first major each one
/// serves and its own key, in ascending order.
final Map<int, List<(int, int)>> primIconVersions = {};

int? resolvePrimIconKeyForMajor(int? key, int? versionMajor) {
  final generations = key == null ? null : primIconVersions[key];
  if (generations == null) return key;
  final major = versionMajor ?? 0;
  var chosen = generations.first.$2;
  for (final (from, id) in generations) {
    if (from <= major) chosen = id;
  }
  return chosen;
}

/// Raises every icon in [kPrimIconArt] into [primIcons] and [primIconsGray]; the app calls it
/// before the first frame, so every painter finds its icons.
Map<int, PrimIconArt> loadPrimIcons() {
  if (primIcons.isNotEmpty) return primIcons;
  final indexOfCharacter = Int32List(kPrimIconPaletteCodeUnits);
  final palette = Int32List(kPrimIconPalette.length);
  var entry = 0;
  for (final MapEntry(key: character, value: argb)
      in kPrimIconPalette.entries) {
    indexOfCharacter[character.codeUnitAt(0)] = entry;
    palette[entry++] = argb;
  }
  final grayPalette = Int32List.fromList([
    0,
    for (final argb in palette.skip(1)) _grayDisabledColor(argb),
  ]);
  for (final MapEntry(key: key, value: art) in kPrimIconArt.entries) {
    if (kPrimIconStatus[key] == PrimIconStatus.rejected) continue;
    final id = parsePrimIconName(key)!;
    if (primIconVersionOf(id) case (final base, final from)) {
      (primIconVersions[base] ??= [])
        ..add((from, id))
        ..sort((a, b) => a.$1.compareTo(b.$1));
    }
    final width = art.indexOf('|');
    final height = art.length ~/ (width + 1);
    final indices = Uint16List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        indices[y * width + x] =
            indexOfCharacter[art.codeUnitAt(y * (width + 1) + x)];
      }
    }
    final pixels = Uint8List(width * height * 4);
    final grayPixels = Uint8List(width * height * 4);
    final alpha = Uint8List(width * height);
    for (var i = 0; i < indices.length; i++) {
      final index = indices[i];
      if (index == 0) continue;
      final argb = palette[index], gray = grayPalette[index] & 0xff;
      pixels[i * 4] = (argb >> 16) & 0xff;
      pixels[i * 4 + 1] = (argb >> 8) & 0xff;
      pixels[i * 4 + 2] = argb & 0xff;
      pixels[i * 4 + 3] = 0xff;
      grayPixels[i * 4] = grayPixels[i * 4 + 1] = grayPixels[i * 4 + 2] = gray;
      grayPixels[i * 4 + 3] = 0xff;
      alpha[i] = 0xff;
    }
    final corners = <int>{};
    var minX = width, minY = height, maxX = -1, maxY = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        if (alpha[i] == 0) continue;
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
        if (palette[indices[i]] != 0xffdddddd) continue;
        final onEdge =
            x == 0 ||
            y == 0 ||
            x == width - 1 ||
            y == height - 1 ||
            alpha[i - 1] == 0 ||
            alpha[i + 1] == 0 ||
            alpha[i - width] == 0 ||
            alpha[i + width] == 0;
        if (onEdge) corners.add(i);
      }
    }
    final inkBounds = maxX < minX
        ? null
        : ui.Rect.fromLTRB(
            minX.toDouble(),
            minY.toDouble(),
            maxX + 1.0,
            maxY + 1.0,
          );
    final rects = _rects(indices, width, height, palette.length);
    final image = _imageOf(rects, palette, width, height);
    final grayImage = _imageOf(rects, grayPalette, width, height);
    primIcons[id] = PrimIconArt(
      width: width,
      height: height,
      rgba: pixels,
      alpha: alpha,
      cornerAa: corners,
      inkBounds: inkBounds,
      image: image,
      sharp: _prescaled(image),
    );
    primIconsGray[id] = PrimIconArt(
      width: width,
      height: height,
      rgba: grayPixels,
      alpha: alpha,
      cornerAa: corners,
      inkBounds: inkBounds,
      image: grayImage,
      sharp: _prescaled(grayImage),
    );
  }
  return primIcons;
}

/// The opaque pixels of [indices] as rectangles of one palette index each, grouped by that
/// index: every run of equal pixels in a row, merged with the identical run beneath it. The six
/// vertices of each rectangle's two triangles follow one another.
List<Float32List> _rects(
  Uint16List indices,
  int width,
  int height,
  int colors,
) {
  final left = Int32List(indices.length ~/ 2 + 1);
  final top = Int32List(left.length);
  final right = Int32List(left.length);
  final bottom = Int32List(left.length);
  final color = Int32List(left.length);
  final rectAbove = Int32List(width);
  final rectHere = Int32List(width);
  final perColor = Int32List(colors);
  var count = 0;
  for (var y = 0; y < height; y++) {
    final row = y * width;
    rectHere.fillRange(0, width, -1);
    var x = 0;
    while (x < width) {
      final index = indices[row + x];
      if (index == 0) {
        x++;
        continue;
      }
      var end = x + 1;
      while (end < width && indices[row + end] == index) {
        end++;
      }
      final above = y == 0 ? -1 : rectAbove[x];
      if (above >= 0 &&
          right[above] == end &&
          color[above] == index &&
          bottom[above] == y) {
        bottom[above] = y + 1;
        rectHere[x] = above;
      } else {
        left[count] = x;
        top[count] = y;
        right[count] = end;
        bottom[count] = y + 1;
        color[count] = index;
        perColor[index]++;
        rectHere[x] = count;
        count++;
      }
      x = end;
    }
    rectAbove.setAll(0, rectHere);
  }
  final vertices = [
    for (var c = 0; c < colors; c++) Float32List(perColor[c] * 12),
  ];
  final filled = Int32List(colors);
  for (var r = 0; r < count; r++) {
    final c = color[r];
    final out = vertices[c];
    final p = filled[c] * 12;
    filled[c]++;
    final l = left[r].toDouble(), t = top[r].toDouble();
    final rr = right[r].toDouble(), bb = bottom[r].toDouble();
    out[p] = l;
    out[p + 1] = t;
    out[p + 2] = rr;
    out[p + 3] = t;
    out[p + 4] = l;
    out[p + 5] = bb;
    out[p + 6] = rr;
    out[p + 7] = t;
    out[p + 8] = rr;
    out[p + 9] = bb;
    out[p + 10] = l;
    out[p + 11] = bb;
  }
  return vertices;
}

/// An image raised on the spot from [rects], one draw per palette entry.
ui.Image _imageOf(
  List<Float32List> rects,
  Int32List palette,
  int width,
  int height,
) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..isAntiAlias = false;
  for (var c = 1; c < rects.length; c++) {
    if (rects[c].isEmpty) continue;
    paint.color = ui.Color(palette[c]);
    canvas.drawVertices(
      ui.Vertices.raw(ui.VertexMode.triangles, rects[c]),
      ui.BlendMode.srcOver,
      paint,
    );
  }
  return recorder.endRecording().toImageSync(width, height);
}

ui.Image _prescaled(ui.Image image) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromLTWH(
      0,
      0,
      (image.width * kPrimIconPrescale).toDouble(),
      (image.height * kPrimIconPrescale).toDouble(),
    ),
    ui.Paint()..filterQuality = ui.FilterQuality.none,
  );
  return recorder.endRecording().toImageSync(
    image.width * kPrimIconPrescale,
    image.height * kPrimIconPrescale,
  );
}

/// The disabled-structure gray of one opaque ARGB color: white for light colors, 170 otherwise.
int _grayDisabledColor(int argb) {
  final r = (argb >> 16) & 0xff, g = (argb >> 8) & 0xff, b = argb & 0xff;
  final v = r + g + b >= 3 * 204 ? 255 : 170;
  return 0xff000000 | (v << 16) | (v << 8) | v;
}

Future<ui.Image> decodeImage(Uint8List bytes) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromList(bytes, completer.complete);
  return completer.future;
}

Future<Map<int, ui.Image>> xnodeFacadesOf(DiagramScene scene) async {
  final out = <int, ui.Image>{};
  for (final xnode in scene.objects) {
    final b = xnode.bounds;
    final image = xnode.image;
    if (b == null || image == null || image.form != LwImageForm.png) continue;
    if (image.width != b.width || image.height != b.height) continue;
    final decoded = img.decodePng(image.data);
    if (decoded == null) continue;
    final px = Uint8List.fromList(
      decoded.getBytes(order: img.ChannelOrder.rgba),
    );
    for (var i = 0; i < px.length; i += 4) {
      final magenta = px[i] == 255 && px[i + 1] == 0 && px[i + 2] == 255;
      px[i + 3] = magenta ? 0 : 255 - px[i + 3];
    }
    out[xnode.oid] = await imageFromRgba(px, image.width, image.height);
  }
  return out;
}

Future<ui.Image> imageFromRgba(Uint8List rgba, int width, int height) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

Future<ui.Image> remapPrimIcon(ui.Image icon, Map<int, int> rgbMapping) async {
  final data = await icon.toByteData();
  if (data == null) return icon;
  final rgba = Uint8List.fromList(data.buffer.asUint8List());
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] == 0) continue;
    final mapped =
        rgbMapping[(rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]];
    if (mapped == null) continue;
    rgba[i] = (mapped >> 16) & 0xff;
    rgba[i + 1] = (mapped >> 8) & 0xff;
    rgba[i + 2] = mapped & 0xff;
  }
  return imageFromRgba(rgba, icon.width, icon.height);
}

const _kCornerAaRung2 = Color(0xFFAAAAAA);

Rect primIconStampRect(Rect nodeRect, int artW, int artH, {int? key}) {
  final placed = key == null
      ? null
      : kPrimIconPlacement[primIconName(
          primIconVersionOf(key)?.$1 ?? primIconOptionOf(key)?.$1 ?? key,
        )];
  if (placed != null) {
    return Rect.fromLTWH(
      nodeRect.left + placed.dx,
      nodeRect.top + placed.dy,
      artW.toDouble(),
      artH.toDouble(),
    );
  }
  return Rect.fromLTWH(
    (nodeRect.center.dx - artW / 2).ceilToDouble(),
    (nodeRect.center.dy - artH / 2).ceilToDouble(),
    artW.toDouble(),
    artH.toDouble(),
  );
}

const int _classVariantTerminalLimit = 15;

int? sceneIconId(SceneObject object, {DiagramScene? scene}) {
  final major = scene?.versionMajor;
  final base = sceneIconBaseKey(object);
  if (base == null) return null;
  final key = resolvePrimIconKeyForMajor(base, major)!;
  if (isPrimitiveIconKey(base)) return key;
  final b = object.bounds;
  if (b == null) return key;
  if (scene != null) {
    final id = resolvePrimIconKeyForMajor(
      sceneClassVariantKey(scene, object),
      major,
    )!;
    final art = primIcons[id];
    if (art != null && art.width == b.width && art.height == b.height) {
      return id;
    }
  }
  for (var t = 0; t <= _classVariantTerminalLimit; t++) {
    final id = resolvePrimIconKeyForMajor(
      classVariantKeyOf(object.classCode, t),
      major,
    )!;
    final art = primIcons[id];
    if (art != null && art.width == b.width && art.height == b.height) {
      return id;
    }
  }
  final legacy = primIcons[key];
  if (legacy != null &&
      (legacy.width != b.width || legacy.height != b.height)) {
    return null;
  }
  return key;
}

PrimIconArt? sceneIconArt(
  SceneObject object,
  DiagramScene scene,
  Map<int, PrimIconArt> icons,
) {
  final base = sceneIconBaseKey(object);
  if (base == null) return null;
  final major = scene.versionMajor;
  final key = resolvePrimIconKeyForMajor(base, major)!;
  if (isPrimitiveIconKey(base)) return icons[key];
  final b = object.bounds;
  final variant =
      icons[resolvePrimIconKeyForMajor(
        sceneClassVariantKey(scene, object),
        major,
      )!];
  if (variant != null &&
      b != null &&
      variant.width == b.width &&
      variant.height == b.height) {
    return variant;
  }
  final legacy = icons[key];
  if (legacy == null || b == null) return legacy;
  return legacy.width == b.width && legacy.height == b.height ? legacy : null;
}

bool sceneIconHit(
  SceneObject object,
  double x,
  double y, {
  DiagramScene? scene,
}) {
  final id = sceneIconId(object, scene: scene);
  final art = id == null ? null : primIcons[id];
  final bounds = object.bounds;
  if (art == null || bounds == null) return true;
  final stamp = primIconStampRect(bounds, art.width, art.height, key: id);
  final ix = (x - stamp.left).floor();
  final iy = (y - stamp.top).floor();
  if (ix < 0 || iy < 0 || ix >= art.width || iy >= art.height) return false;
  return art.alpha[iy * art.width + ix] > 0;
}

int? primIconInkEdge(
  SceneObject object, {
  required bool horizontal,
  required int cross,
  required int sign,
  DiagramScene? scene,
}) {
  final id = sceneIconId(object, scene: scene);
  final art = id == null ? null : primIcons[id];
  final b = object.bounds;
  if (art == null || b == null) return null;
  final stamp = primIconStampRect(b, art.width, art.height, key: id);
  if (horizontal) {
    final iy = (cross - stamp.top).floor();
    if (iy < 0 || iy >= art.height) return null;
    final base = iy * art.width;
    if (sign >= 0) {
      for (var ix = 0; ix < art.width; ix++) {
        if (art.alpha[base + ix] > 0) return stamp.left.floor() + ix;
      }
    } else {
      for (var ix = art.width - 1; ix >= 0; ix--) {
        if (art.alpha[base + ix] > 0) return stamp.left.floor() + ix + 1;
      }
    }
    return null;
  }
  final ix = (cross - stamp.left).floor();
  if (ix < 0 || ix >= art.width) return null;
  if (sign >= 0) {
    for (var iy = 0; iy < art.height; iy++) {
      if (art.alpha[iy * art.width + ix] > 0) return stamp.top.floor() + iy;
    }
  } else {
    for (var iy = art.height - 1; iy >= 0; iy--) {
      if (art.alpha[iy * art.width + ix] > 0) return stamp.top.floor() + iy + 1;
    }
  }
  return null;
}

typedef _BdWireSeg = ({
  bool horizontal,
  int lo,
  int hi,
  int bandLo,
  int bandHi,
});

class BdScene {
  BdScene(this.table, {Set<int>? wireOids}) : _wireOids = wireOids;

  final Set<int>? _wireOids;

  final DiagramScene table;

  late final List<LwPaint> paint = [
    for (final item in table.paint)
      if (item.object.wire == null ||
          (_wireOids?.contains(item.object.oid) ?? true))
        item,
  ];

  List<SceneObject> get ordered => table.drawn;

  List<SceneObject> get drawable => ordered;

  late final Set<int> disabledOids = {
    for (final o in table.drawn)
      if (o.disabled) o.oid,
  };

  late final Set<int> errorCaseOids = {
    for (final o in table.drawn)
      if (o.errorCase) o.oid,
  };

  late final Rect content = sceneContentRect(
    drawable.where((o) => o.role != SceneRole.wire),
  );

  final Map<BdRunKey, BdTextRun> textLayoutCache = {};

  final Map<BdGlyphKey, BdGlyph> textGlyphCache = {};

  bool recordPaintedText = false;

  final List<({String text, Rect rect, double fontSize})> paintedText = [];

  void dispose() {
    for (final run in textLayoutCache.values) {
      run.dispose();
    }
    textLayoutCache.clear();
    for (final glyph in textGlyphCache.values) {
      glyph.dispose();
    }
    textGlyphCache.clear();
    paintedText.clear();
  }
}

typedef BdRunKey = (
  String text,
  int color,
  double fontSize,
  FontWeight fontWeight,
  FontStyle? fontStyle,
  int lineCount,
  String fontFamily,
);

typedef BdGlyphKey = (
  String glyph,
  int color,
  double fontSize,
  FontWeight fontWeight,
  FontStyle? fontStyle,
  String fontFamily,
);

const double kBdTextSize = 12.0;

const double kBdTextLineHeight = 14.5 / kBdTextSize;

double bdLineBox(double fontSize) =>
    (fontSize * kBdTextLineHeight).ceilToDouble();

const double kBdTextOverdrawAlpha = 0.75;

const double kBdTextOverdrawAlphaBold = 0.15;

Offset bdCenteredTextAnchor(Rect box, Size text) => Offset(
  box.left + ((box.width - text.width) / 2).floorToDouble(),
  box.top + ((box.height - text.height) / 2).floorToDouble(),
);

double bdCenteredTextTop(Rect box, double textHeight) =>
    box.top + ((box.height - textHeight) / 2).floorToDouble();

double bdCenteredLabelLeft(Rect bounds, double textWidth) =>
    bounds.left + ((bounds.width - textWidth - 1) / 2).floorToDouble();

class BdGlyph {
  BdGlyph({
    required this.main,
    required this.dim,
    required this.advance,
    required this.baseline,
  });

  final TextPainter main;

  final TextPainter dim;

  final int advance;

  final double baseline;

  void dispose() {
    main.dispose();
    dim.dispose();
  }
}

class BdTextRun {
  BdTextRun({
    required this.text,
    required this.width,
    required this.height,
    required this.fontSize,
    required ui.Picture picture,
  }) : _picture = picture;

  final String text;

  final double width;

  final double height;

  final double fontSize;

  final ui.Picture _picture;

  Size get size => Size(width, height);

  void paint(Canvas canvas, Offset at) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..drawPicture(_picture)
      ..restore();
  }

  void dispose() => _picture.dispose();
}

class BdDiagramPainter extends CustomPainter {
  BdDiagramPainter({
    required this.scene,
    required this.origin,
    this.subViIcons = const {},
    this.xnodeFacades = const {},
    this.primIcons = const {},
    this.primIconsGray = const {},
    this.iconFilterQuality = FilterQuality.none,
    this.canvasScale = 1,
    this.drawDotGrid = true,
    this.gridSpacing,
    this.style = const BdRenderStyle(),
  });

  final BdScene scene;

  BdGlyph _glyph(
    String glyph,
    Color color,
    double fontSize,
    FontWeight fontWeight,
    FontStyle? fontStyle,
    String fontFamily,
  ) {
    final key = (
      glyph,
      color.toARGB32(),
      fontSize,
      fontWeight,
      fontStyle,
      fontFamily,
    );
    final cached = scene.textGlyphCache[key];
    if (cached != null) return cached;
    TextPainter build(Color inkColor) => TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
          color: inkColor,
          fontSize: fontSize,
          height: kBdTextLineHeight,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
          fontFamily: fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final main = build(color);
    final hinted =
        fontFamily == bdTextFontFamily &&
            fontSize == kBdTextSize &&
            glyph.length == 1
        ? bdHintedAdvance(
            glyph.codeUnitAt(0),
            bold: fontWeight.value >= FontWeight.w700.value,
          )
        : null;
    final overdraw = fontWeight.value >= FontWeight.w700.value
        ? kBdTextOverdrawAlphaBold
        : kBdTextOverdrawAlpha;
    final slot = BdGlyph(
      main: main,
      dim: build(color.withValues(alpha: color.a * overdraw)),
      advance: hinted ?? main.width.round(),
      baseline: main.computeDistanceToActualBaseline(TextBaseline.alphabetic),
    );
    scene.textGlyphCache[key] = slot;
    return slot;
  }

  BdTextRun _layoutText(
    String text, {
    required Color color,
    double fontSize = kBdTextSize,
    FontWeight fontWeight = FontWeight.w400,
    FontStyle? fontStyle,
    String? fontFamily,
    int? maxLines,
  }) {
    final family = fontFamily ?? bdTextFontFamily;
    var lineCount = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0a) lineCount++;
    }
    if (maxLines != null && maxLines < lineCount) lineCount = maxLines;
    final key = (
      text,
      color.toARGB32(),
      fontSize,
      fontWeight,
      fontStyle,
      lineCount,
      family,
    );
    final cached = scene.textLayoutCache[key];
    if (cached != null) return cached;

    final lineHeight = bdLineBox(fontSize);
    final lines = text.split('\n');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    var width = 0.0;
    for (final dimPass in [true, false]) {
      var lineTop = 0.0;
      for (var line = 0; line < lineCount; line++) {
        var x = 0.0;
        for (final rune in lines[line].runes) {
          final slot = _glyph(
            String.fromCharCode(rune),
            color,
            fontSize,
            fontWeight,
            fontStyle,
            family,
          );
          final pen = Offset(
            x,
            lineTop + slot.baseline.roundToDouble() - slot.baseline,
          );
          (dimPass ? slot.dim : slot.main).paint(canvas, pen);
          x += slot.advance;
        }
        width = math.max(width, x);
        lineTop += lineHeight;
      }
    }
    final run = BdTextRun(
      text: text,
      width: width,
      height: lineHeight * lineCount,
      fontSize: fontSize,
      picture: recorder.endRecording(),
    );
    scene.textLayoutCache[key] = run;
    return run;
  }

  void _paintText(Canvas canvas, BdTextRun run, Offset at, {Rect? clip}) {
    at = Offset(at.dx.roundToDouble(), at.dy.roundToDouble());
    if (clip != null) {
      canvas
        ..save()
        ..clipRect(clip);
    }
    run.paint(canvas, at);
    if (clip != null) canvas.restore();
    if (!scene.recordPaintedText) return;
    scene.paintedText.add((
      text: run.text,
      rect: clip == null ? at & run.size : (at & run.size).intersect(clip),
      fontSize: run.fontSize,
    ));
  }

  final Offset origin;

  List<SceneObject> get objects => scene.ordered;
  Set<int> get disabledOids => scene.disabledOids;
  Set<int> get errorCaseOids => scene.errorCaseOids;

  final Map<int, ViIcon> subViIcons;

  final Map<int, ui.Image> xnodeFacades;

  final Map<int, PrimIconArt> primIcons;

  final Map<int, PrimIconArt> primIconsGray;

  final BdRenderStyle style;

  Color _dimFor(int oid, Color color) => disabledOids.contains(oid)
      ? bdDimDisabled(color).withValues(alpha: color.a)
      : color;

  final FilterQuality iconFilterQuality;

  final double canvasScale;

  final bool drawDotGrid;

  /// The spacing of the block diagram's alignment grid, drawn under everything else where given: lines on its
  /// multiples from the heap's origin, darker on its column and row 0.
  final int? gridSpacing;

  Rect _rectOf(SceneObject object) => object.rect.shift(-origin);

  @override
  void paint(Canvas canvas, Size size) {
    scene.paintedText.clear();
    canvas.scale(canvasScale);
    size = Size(size.width / canvasScale, size.height / canvasScale);
    canvas.drawRect(Offset.zero & size, Paint()..color = kBdCanvas);
    for (final item in scene.paint) {
      if (item.part != LwPaintPart.whole) continue;
      if (scene.table.of(item.object)?.role != SceneRole.structure) continue;
      if (_rgbOf(item.color) case final background?) {
        canvas.drawRect(
          _paintRect(item),
          _solidNoAa(_dimFor(item.object.oid, background)),
        );
      }
    }
    if (drawDotGrid) _drawDotGrid(canvas, size);
    if (gridSpacing case final spacing? when spacing > 0) {
      _drawAlignmentGrid(canvas, size, spacing);
    }

    final arrayShellOids = {
      for (final o in objects)
        if (o.cls == LwObjectClass.numeric && o.parentOid != null) o.parentOid!,
    };
    final drawnSegments = <_BdWireSeg>[];
    final stampedPrimIcons = <({Rect dst, int id})>[];
    for (final item in scene.paint) {
      final object = scene.table.of(item.object)!;
      final flags = item.flags;
      switch (item.part) {
        case LwPaintPart.backing:
          _paintLabelBacking(canvas, object);
          continue;
        case LwPaintPart.text:
          _paintCaption(canvas, object);
          continue;
        case LwPaintPart.arrow:
          _paintAttachmentArrow(canvas, item);
          continue;
        case LwPaintPart.strip:
          _drawCaseSelector(canvas, _rectOf(object));
          continue;
        case LwPaintPart.coercionDot:
          _paintCoercionDot(canvas, item);
          continue;
        case LwPaintPart.brokenCross:
          _paintBrokenCross(canvas, item);
          continue;
        case LwPaintPart.header ||
            LwPaintPart.bar ||
            LwPaintPart.item ||
            LwPaintPart.nodeRow ||
            LwPaintPart.rowArrow:
          _paintReferencePart(canvas, item);
          continue;
        case LwPaintPart.whole:
      }
      if (flags.shellWrap) continue;
      if (flags.glyph) {
        _paintGlyph(canvas, item, object);
        continue;
      }
      if (flags.wireTerminal) {
        _paintWireTerminal(canvas, item);
        continue;
      }
      if (item.object.wire != null) {
        _drawSceneWire(canvas, item, object, drawnSegments);
        _paintWireObject(canvas, object);
        continue;
      }
      final painted = object.structure == null ? _rgbOf(item.color) : null;
      if (object.cls == LwObjectClass.formulaNode ||
          object.cls == LwObjectClass.matlabScriptNode) {
        _paintTextNode(canvas, item, painted);
        continue;
      }
      if (painted case final border? when object.role == SceneRole.node) {
        _paintBorder(canvas, item, border);
        continue;
      }
      switch (object.role) {
        case SceneRole.decoration:
          _paintDecoration(canvas, object);
        case SceneRole.wire:
          _paintWireObject(canvas, object);
        case SceneRole.structure:
          _paintStructure(canvas, object, arrayShellOids: arrayShellOids);
        case SceneRole.unknown ||
            SceneRole.frame ||
            SceneRole.node ||
            SceneRole.terminal ||
            SceneRole.terminalCluster ||
            SceneRole.control ||
            SceneRole.part:
          _paintSolid(canvas, object, stampedPrimIcons, painted);
      }
    }
  }

  bool _isBackdrop(SceneObject deco) {
    final bounds = deco.rect;
    for (final other in objects) {
      if (other.role != SceneRole.node &&
          other.role != SceneRole.structure &&
          other.role != SceneRole.terminal) {
        continue;
      }
      if (identical(other, deco)) continue;
      final b = other.rect;
      if (b.left >= bounds.left &&
          b.top >= bounds.top &&
          b.right <= bounds.right &&
          b.bottom <= bounds.bottom) {
        return true;
      }
    }
    return false;
  }

  void _paintDecoration(Canvas canvas, SceneObject object) {
    if (object.cls == LwObjectClass.attachmentArrow) {
      return;
    }
    final rect = _rectOf(object);
    final decoded =
        bdDecodedColor(object.background) ?? bdDecodedColor(object.content);
    if (decoded != null) {
      canvas.drawRect(rect, Paint()..color = _dimFor(object.oid, decoded));
    } else if (!_isBackdrop(object)) {
      canvas.drawRect(
        rect,
        Paint()..color = _dimFor(object.oid, const Color(0xFFF4F4F4)),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = _dimFor(object.oid, Colors.black.withValues(alpha: 0.45))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }
  }

  static const Set<LwObjectClass> _glyphStructures = {
    LwObjectClass.forLoop,
    LwObjectClass.whileLoop,
    LwObjectClass.caseStructure,
    LwObjectClass.flatSequence,
    LwObjectClass.disableStructure,
  };

  void _paintGlyph(Canvas canvas, LwPaint item, SceneObject object) {
    var owner = scene.table.parentOf(object);
    while (owner != null && owner.structure == null) {
      owner = scene.table.parentOf(owner);
    }
    final bmp = item.object.terminal?.termBmps;
    if (owner == null || !_glyphStructures.contains(owner.cls) || bmp == null) {
      return;
    }
    _drawStructureTerminal(
      canvas,
      sceneRect(item.rect).shift(-origin),
      bmp,
      disabled: item.flags.disabled,
    );
  }

  void _paintCoercionDot(Canvas canvas, LwPaint item) {
    final r = sceneRect(item.rect).shift(-origin);
    final across = item.flags.fromTop || item.flags.fromBottom;
    final depth = (across ? r.height : r.width).round();
    final base = across ? r.width : r.height;
    final ink = _solidNoAa(kBdCoercionRed);
    for (var d = 0; d < depth; d++) {
      final row = item.flags.fromBottom ? r.bottom - 1 - d : r.top + d;
      canvas.drawRect(
        across
            ? Rect.fromLTWH(r.left + d, row, base - 2 * d, 1)
            : Rect.fromLTWH(r.left + d, r.top + d, 1, base - 2 * d),
        ink,
      );
    }
  }

  void _paintBrokenCross(Canvas canvas, LwPaint item) {
    final r = sceneRect(item.rect).shift(-origin);
    bool covers(int x, int y) =>
        x >= 0 &&
        y >= 0 &&
        y < kBdBrokenCrossRows.length &&
        x < 8 &&
        (kBdBrokenCrossRows[y] >> (7 - x)) & 1 == 1;
    final red = _solidNoAa(kBdCoercionRed);
    final black = _solidNoAa(Colors.black);
    for (var y = -1; y <= kBdBrokenCrossRows.length; y++) {
      for (var x = -1; x <= 8; x++) {
        final edge =
            covers(x - 1, y) ||
            covers(x + 1, y) ||
            covers(x, y - 1) ||
            covers(x, y + 1);
        if (!covers(x, y) && !edge) continue;
        canvas.drawRect(
          Rect.fromLTWH(r.left + x, r.top + y, 1, 1),
          covers(x, y) ? red : black,
        );
      }
    }
  }

  void _paintWireTerminal(Canvas canvas, LwPaint item) {
    final wire = item.wire;
    final object = scene.table.of(wire);
    if (wire == null || object == null) return;
    final (:color, disabled: wireDisabled, errorBraid: _) = _wireInk(
      item,
      wire,
      object,
    );
    final holders = item.object.terminal?.terminals ?? const <LwObject>[];
    _drawBorderTerminalChrome(
      canvas,
      sceneRect(item.rect).shift(-origin),
      holders.isEmpty ? null : holders.first.terminalHolder?.role,
      item.flags,
      item.flags.disabled && !wireDisabled ? bdDimDisabled(color) : color,
    );
  }

  void _paintStructure(
    Canvas canvas,
    SceneObject object, {
    required Set<int> arrayShellOids,
  }) {
    {
      if (object.cls == LwObjectClass.cluster) {
        final rect = _rectOf(object);
        if (rect.width <= 40 && rect.height <= 24) {
          _drawSmallClusterBox(canvas, object, rect);
          return;
        }
      }
      final rect = _rectOf(object);
      final structDisabled = disabledOids.contains(object.oid);
      final structColor = switch (bdDecodedColor(object.chrome)) {
        null => null,
        final c => _dimFor(object.oid, c),
      };
      if (object.cls == LwObjectClass.array &&
          arrayShellOids.contains(object.oid)) {
        _drawArrayConstantShell(canvas, object);
        return;
      }
      if (object.isFrame) return;
      switch (object.structure == null ? null : object.cls) {
        case LwObjectClass.forLoop:
          _drawForLoopBorder(canvas, rect, disabled: structDisabled);
        case LwObjectClass.whileLoop:
          _drawWhileLoopBand(
            canvas,
            rect,
            structColor,
            disabled: structDisabled,
          );
        case LwObjectClass.caseStructure:
          _drawStructureHatchBorder(
            canvas,
            rect,
            object.bounds!.left.toInt(),
            object.bounds!.top.toInt(),
            disabled: structDisabled,
            error: errorCaseOids.contains(object.oid),
          );
          if (object.model.objFlagsCaseStructure?.caseInsensitive ?? false) {
            _drawCaseInsensitiveBadge(
              canvas,
              rect,
              disabled: structDisabled,
              oid: object.oid,
            );
          }
        case LwObjectClass.eventStructure:
          _drawEventStructureBorder(canvas, rect, object.oid);
        case LwObjectClass.flatSequence:
          _drawFlatSequenceBorder(canvas, rect, object);
        case LwObjectClass.disableStructure:
          if (object.flags.showsDisabled) {
            final gray = _solidNoAa(
              _dimFor(object.oid, const Color(0xFF999999)),
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, rect.width, 1),
              gray,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
              gray,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, 1, rect.height),
              gray,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.right - 1, rect.top, 1, rect.height),
              gray,
            );
          } else {
            final black = _solidNoAa(_dimFor(object.oid, Colors.black));
            final hatchPts = <double>[];
            void hatchCell(double x, double y) {
              final rx = (x - rect.left).round() & 3;
              final ry = ((y - rect.top).round() + 1) & 3;
              if (kBdStructureHatch[ry][rx] == '#') {
                hatchPts
                  ..add(x + 0.5)
                  ..add(y + 0.5);
              }
            }

            for (var y = rect.top; y < rect.bottom; y++) {
              for (var k = 0; k < 3; k++) {
                hatchCell(rect.left + k, y);
                hatchCell(rect.right - 3 + k, y);
              }
            }
            for (var y = rect.bottom - 3; y < rect.bottom; y++) {
              for (var x = rect.left + 3; x < rect.right - 3; x++) {
                hatchCell(x, y);
              }
            }
            _drawCellPoints(
              canvas,
              hatchPts,
              _dimFor(object.oid, const Color(0xFF777777)),
            );
            canvas.drawRect(
              Rect.fromLTRB(
                rect.left + 3,
                rect.top,
                rect.right - 3,
                rect.top + 1,
              ),
              black,
            );
          }
        default:
          final frame =
              structColor ??
              _dimFor(object.oid, _kindColor(SceneRole.structure));
          canvas.drawRect(
            rect,
            Paint()
              ..color = frame
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
          canvas.drawRect(
            rect.deflate(3),
            Paint()
              ..color = frame.withValues(alpha: 0.55)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0,
          );
          return;
      }
    }
  }

  Rect _paintRect(LwPaint item) => Rect.fromLTRB(
    item.rect.left.toDouble(),
    item.rect.top.toDouble(),
    item.rect.right.toDouble(),
    item.rect.bottom.toDouble(),
  ).shift(-origin);

  Color? _rgbOf(LwColor c) => c.kind == LwColorKind.rgb
      ? Color.fromARGB(0xFF, c.red, c.green, c.blue)
      : null;

  void _paintBorder(Canvas canvas, LwPaint item, Color color) {
    final rect = _paintRect(item);
    final ink = _solidNoAa(_dimFor(item.object.oid, color));
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, 1), ink);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
      ink,
    );
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, 1, rect.height), ink);
    canvas.drawRect(
      Rect.fromLTWH(rect.right - 1, rect.top, 1, rect.height),
      ink,
    );
  }

  /// A formula or script node: its interior in [background], inside a black line, a band 5 pixels wide of
  /// [kBdTextNodeBand] and a black line.
  void _paintTextNode(Canvas canvas, LwPaint item, Color? background) {
    final rect = _paintRect(item);
    final oid = item.object.oid;
    if (rect.width < 2 * kBdTextNodeEdge || rect.height < 2 * kBdTextNodeEdge) {
      return;
    }
    canvas.drawRect(rect, _solidNoAa(_dimFor(oid, Colors.black)));
    canvas.drawRect(rect.deflate(1), _solidNoAa(_dimFor(oid, kBdTextNodeBand)));
    canvas.drawRect(
      rect.deflate(kBdTextNodeEdge - 1),
      _solidNoAa(_dimFor(oid, Colors.black)),
    );
    canvas.drawRect(
      rect.deflate(kBdTextNodeEdge),
      _solidNoAa(_dimFor(oid, background ?? Colors.white)),
    );
  }

  /// The header, bar or item row of a property or invoke node, a strip or node row of an expanded node, or the
  /// arrow of a row, as [LwPaintPart] describes each.
  void _paintReferencePart(Canvas canvas, LwPaint item) {
    final color = _rgbOf(item.color);
    if (color == null) return;
    final rect = _paintRect(item);
    final oid = item.object.oid;
    switch (item.part) {
      case LwPaintPart.bar:
        canvas.drawRect(rect, _solidNoAa(_dimFor(oid, Colors.white)));
        canvas.drawRect(
          Rect.fromLTRB(rect.left, rect.top + 1, rect.right, rect.top + 6),
          _solidNoAa(_dimFor(oid, color)),
        );
      case LwPaintPart.item:
        canvas.drawRect(rect, _solidNoAa(_dimFor(oid, color)));
        if (!item.flags.unlined) {
          canvas.drawRect(
            Rect.fromLTWH(rect.left, rect.top, rect.width, 1),
            _solidNoAa(_dimFor(oid, Colors.black)),
          );
        }
      case LwPaintPart.nodeRow:
        final ink = _solidNoAa(_dimFor(oid, color));
        canvas.drawRect(rect, _solidNoAa(_dimFor(oid, Colors.white)));
        canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, 1), ink);
        if (item.flags.last) {
          canvas.drawRect(
            Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
            ink,
          );
        }
      case LwPaintPart.rowArrow:
        final ink = _solidNoAa(_dimFor(oid, color));
        final w = rect.width.round(), h = rect.height.round();
        for (var k = 0; k < h; k++) {
          final width = math.min(math.min(k + 1, h - k), w);
          canvas.drawRect(
            Rect.fromLTWH(rect.left, rect.top + k, width.toDouble(), 1),
            ink,
          );
        }
      default:
        canvas.drawRect(rect, _solidNoAa(_dimFor(oid, color)));
    }
  }

  void _paintWireObject(Canvas canvas, SceneObject object) {
    final rect = _rectOf(object);
    if (rect.width == 0 && rect.height == 0) return;
    canvas.drawLine(
      rect.topLeft,
      rect.bottomRight,
      Paint()
        ..color = _kindColor(SceneRole.wire)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.square,
    );
  }

  void _paintLabelBacking(Canvas canvas, SceneObject object) {
    final rect = _rectOf(object);
    final backing = bdDecodedColor(object.background!);
    if (backing == null) return;
    canvas.drawRect(rect, Paint()..color = _dimFor(object.oid, Colors.black));
    canvas.drawRect(
      rect.deflate(1),
      Paint()..color = _dimFor(object.oid, backing),
    );
  }

  void _paintSolid(
    Canvas canvas,
    SceneObject object,
    List<({Rect dst, int id})> stampedPrimIcons,
    Color? painted,
  ) {
    final rect = _rectOf(object);
    if (object.cls == LwObjectClass.cluster &&
        rect.width <= 40 &&
        rect.height <= 24) {
      _drawSmallClusterBox(canvas, object, rect);
      return;
    }
    switch (object.role) {
      case SceneRole.terminal:
        _paintTerminal(canvas, object, rect, painted);
      case SceneRole.node:
        _paintNode(canvas, object, rect, stampedPrimIcons);
      case SceneRole.unknown ||
          SceneRole.structure ||
          SceneRole.frame ||
          SceneRole.terminalCluster ||
          SceneRole.wire ||
          SceneRole.decoration ||
          SceneRole.control ||
          SceneRole.part:
        _paintPlainSolid(canvas, object, rect);
    }
  }

  String? _constValueText(SceneObject object) {
    if (object.role != SceneRole.terminal) return null;
    final bounds = object.bounds;
    if (bounds == null || bounds.width <= 0 || bounds.height <= 0) return null;
    final constant = scene.table.parentOf(object)?.constant;
    final value = constant?.numeric;
    return value == null ? null : formatConstantValue(value, constant!.format);
  }

  /// A terminal box, drawn in the color [painted] the paint list gives it where it gives one.
  void _paintTerminal(
    Canvas canvas,
    SceneObject object,
    Rect rect,
    Color? painted,
  ) {
    final isIndicator = object.indicator;
    final constValue = _constValueText(object);
    final box = rect;
    final shellParent = scene.table.parentOf(object);
    final boolValue = shellParent?.constant?.boolean;
    if (boolValue != null && box.width == 16 && box.height == 14) {
      _drawBoolConstant(
        canvas,
        box,
        boolValue,
        disabled: disabledOids.contains(object.oid),
      );
      return;
    }
    final kind = TypeKind.of(object);
    final artType = object.typeCode ?? kind.artCode?.value;
    if (artType != null &&
        painted != null &&
        isIndicator != null &&
        box.width == 32 &&
        box.height == 16) {
      final elementKind = LwTypeCode(artType) == LwTypeCode.array
          ? object.elementTypeCode
          : null;
      final art = elementKind != null
          ? bdArrayTerminalArtFor(elementKind, indicator: isIndicator == true)
          : bdTerminalArtFor(artType, indicator: isIndicator == true);
      if (art != null) {
        _drawTerminalArt(
          canvas,
          box,
          art,
          painted,
          disabled: disabledOids.contains(object.oid),
        );
        return;
      }
    }
    final typed = painted != null || kind.known || object.foreground != null;
    final tint = _dimFor(
      object.oid,
      painted ??
          (kind.known
              ? kind.tint
              : (bdDecodedColor(object.foreground) ?? kBdUnknownTerminalFill)),
    );
    final border = typed ? tint : _dimFor(object.oid, const Color(0xFF5A5A5A));
    if (object.cls == LwObjectClass.numeric &&
        shellParent?.cls == LwObjectClass.array) {
      return;
    }
    if (isIndicator == true) {
      canvas.drawRect(
        box,
        Paint()
          ..color = border
          ..isAntiAlias = false,
      );
      canvas.drawRect(
        box.deflate(1),
        Paint()
          ..color = Colors.white
          ..isAntiAlias = false,
      );
    } else {
      canvas.drawRect(box, Paint()..color = Colors.white);
      canvas.drawRect(
        box.deflate(1),
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      if (object.cls == LwObjectClass.string && box.width > 8) {
        canvas.drawRect(
          Rect.fromLTWH(box.left, box.top, 4, box.height),
          _solidNoAa(border),
        );
      }
      if (object.cls == LwObjectClass.path &&
          box.width > 14 &&
          box.height >= 17) {
        const glyphRows = [
          '####..',
          '#..#..',
          '#..#..',
          '####..',
          '...#..',
          '...#..',
          '..####',
          '..#..#',
          '..#..#',
          '..####',
        ];
        final ink = _solidNoAa(border);
        for (var r = 0; r < glyphRows.length; r++) {
          for (var c = 0; c < glyphRows[r].length; c++) {
            if (glyphRows[r].codeUnitAt(c) != 0x23) continue;
            canvas.drawRect(
              Rect.fromLTWH(box.left + 3 + c, box.top + 4 + r, 1, 1),
              ink,
            );
          }
        }
      }
    }
    final isConstant =
        constValue != null || shellParent?.cls == LwObjectClass.constant;
    if (isIndicator != true &&
        !isConstant &&
        box.width > 10 &&
        box.height > 10) {
      canvas.drawRect(
        box.deflate(3.5),
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }
    if (isIndicator != null && box.height >= 12 && box.width >= 12) {
      final indicator = isIndicator == true;
      final cy = box.center.dy;
      final double tipX;
      if (indicator) {
        tipX = box.left + 7;
      } else {
        tipX = box.right - 3;
      }
      final shade = Rect.fromLTRB(
        indicator ? box.left + 3 : box.right - 10,
        box.top + 4,
        indicator ? box.left + 10 : box.right - 3,
        box.bottom - 4,
      );
      canvas.drawRect(shade, Paint()..color = tint.withValues(alpha: 0.25));
      final tri = Path()
        ..moveTo(tipX - 3, cy - 3.5)
        ..lineTo(tipX, cy)
        ..lineTo(tipX - 3, cy + 3.5)
        ..close();
      canvas.drawPath(
        tri,
        Paint()
          ..color = _dimFor(object.oid, Colors.black).withValues(alpha: 0.87),
      );
    }
    var hasRadixMarker = false;
    if (constValue != null) {
      final marker =
          kBdRadixMarkerGlyphs[formatConversion(shellParent?.constant?.format)];
      final radixPart = marker == null
          ? null
          : scene.table
                .childrenOf(object)
                .where(
                  (part) =>
                      part.cls == LwObjectClass.controlPart &&
                      part.bounds != null,
                )
                .firstOrNull;
      if (marker != null && radixPart != null) {
        final (dx, dy, rows) = marker;
        final corner = radixPart.bounds!.shift(-origin).topLeft;
        hasRadixMarker = true;
        final ink = _solidNoAa(tint);
        for (var r = 0; r < rows.length; r++) {
          for (var c = 0; c < rows[r].length; c++) {
            if (rows[r].codeUnitAt(c) != 0x23) continue;
            canvas.drawRect(
              Rect.fromLTWH(corner.dx + dx + c, corner.dy + dy + r, 1, 1),
              ink,
            );
          }
        }
      }
    }
    if (constValue != null && box.width >= 12 && box.height >= 12) {
      final run = _layoutText(
        constValue,
        color: _dimFor(object.oid, Colors.black),
        maxLines: 1,
      );
      _paintText(
        canvas,
        run,
        Offset(box.right - 4 - run.width, bdCenteredTextTop(box, run.height)),
        clip: box.deflate(hasRadixMarker ? 2 : 1),
      );
    }
    final glyph =
        constValue != null ||
            object.typeCode == null ||
            (shellParent?.cls == LwObjectClass.constant &&
                sceneDrawnConstText(shellParent) != null)
        ? null
        : _terminalTexts[object.typeCode!];
    if (glyph != null &&
        box.width >= 6.0 * glyph.length + 10 &&
        box.height >= 13) {
      final run = _layoutText(
        glyph,
        color: border,
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
      );
      _paintText(canvas, run, bdCenteredTextAnchor(box, run.size));
    }
  }

  void _paintNode(
    Canvas canvas,
    SceneObject object,
    Rect rect,
    List<({Rect dst, int id})> stampedPrimIcons,
  ) {
    final isSubVi = object.isSubVi;
    final facade = xnodeFacades[object.oid];
    if (facade != null) {
      canvas.drawImageRect(
        facade,
        Rect.fromLTWH(0, 0, facade.width.toDouble(), facade.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.none,
      );
      return;
    }
    if (object.cls == LwObjectClass.bundleByName) {
      _paintGrowableNode(canvas, object, rect);
      return;
    }
    final icon = subViIcons[object.oid];
    final iconKey = sceneIconBaseKey(object);
    final disabled = disabledOids.contains(object.oid);
    final primIcon =
        (disabled ? sceneIconArt(object, scene.table, primIconsGray) : null) ??
        sceneIconArt(object, scene.table, primIcons);
    if (primIcon != null) {
      final filter =
          iconFilterQuality == FilterQuality.none ||
              canvasScale >= kPrimIconPrescale
          ? FilterQuality.none
          : iconFilterQuality;
      final dst = primIconStampRect(
        rect,
        primIcon.width,
        primIcon.height,
        key: iconKey,
      );
      final art = filter == FilterQuality.none
          ? primIcon.image
          : primIcon.sharp;
      canvas.drawImageRect(
        art,
        Rect.fromLTWH(0, 0, art.width.toDouble(), art.height.toDouble()),
        dst,
        Paint()..filterQuality = filter,
      );
      final ladderId = disabled
          ? null
          : sceneIconId(object, scene: scene.table);
      final corners =
          (ladderId == null ? null : primIcons[ladderId]?.cornerAa) ??
          const <int>{};
      for (final artIndex in corners) {
        final artWidth = primIcon.width;
        final cornerX = dst.left + artIndex % artWidth;
        final cornerY = dst.top + artIndex ~/ artWidth;
        var beneathCorner = false;
        Color? restore;
        for (final prior in stampedPrimIcons.reversed) {
          final localX = (cornerX - prior.dst.left).round();
          final localY = (cornerY - prior.dst.top).round();
          final priorArt = primIcons[prior.id];
          if (priorArt == null ||
              localX < 0 ||
              localY < 0 ||
              localX >= priorArt.width ||
              localY >= priorArt.height) {
            continue;
          }
          final priorIndex = localY * priorArt.width + localX;
          if (priorArt.alpha[priorIndex] == 0) continue;
          if (priorArt.cornerAa.contains(priorIndex)) {
            beneathCorner = true;
            continue;
          }
          restore = Color.fromARGB(
            0xff,
            priorArt.rgba[priorIndex * 4],
            priorArt.rgba[priorIndex * 4 + 1],
            priorArt.rgba[priorIndex * 4 + 2],
          );
          break;
        }
        final rung = restore ?? (beneathCorner ? _kCornerAaRung2 : null);
        if (rung != null) {
          canvas.drawRect(
            Rect.fromLTWH(cornerX, cornerY, 1, 1),
            _solidNoAa(rung),
          );
        }
      }
      if (ladderId != null) {
        stampedPrimIcons.add((dst: dst, id: ladderId));
      }
    } else if (icon != null) {
      paintLegacyIcon(canvas, icon, rect);
    } else {
      final fill = _dimFor(
        object.oid,
        isSubVi ? kBdSubViNodeFill : kBdPrimitiveNodeFill,
      );
      canvas.drawRect(rect, Paint()..color = fill);
    }
    if (primIcon == null) {
      final ring = _solidNoAa(_dimFor(object.oid, Colors.black));
      canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, 1), ring);
      canvas.drawRect(
        Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
        ring,
      );
      canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, 1, rect.height), ring);
      canvas.drawRect(
        Rect.fromLTWH(rect.right - 1, rect.top, 1, rect.height),
        ring,
      );
    }
    final glyph = switch (scenePrimResId(object)) {
      final id? when icon == null && primIcon == null => PrimFallbackGlyph.of(
        id,
      ),
      _ => null,
    };
    if (glyph != null && rect.width >= 14 && rect.height >= 12) {
      final run = _layoutText(
        glyph,
        color: _dimFor(object.oid, Colors.black).withValues(alpha: 0.75),
        fontSize: glyph.length > 2 ? 8.0 : 12,
        maxLines: 1,
      );
      _paintText(canvas, run, bdCenteredTextAnchor(rect, run.size));
    }
  }

  void _paintGrowableNode(Canvas canvas, SceneObject object, Rect rect) {
    canvas.drawRect(
      rect,
      Paint()..color = _dimFor(object.oid, const Color(0xFF444444)),
    );
    canvas.drawRect(
      rect.deflate(1),
      Paint()..color = _dimFor(object.oid, Colors.white),
    );
    final rows = <Rect>[];
    final rowTerms = <(SceneObject, Rect)>[];
    final cells = <Rect>[];
    final node = object.bounds!;
    final nodeH = node.height;
    final nodeW = node.width;
    for (final dco in scene.table.childrenOf(object)) {
      if (dco.cls != LwObjectClass.terminalHolder) continue;
      for (final t in scene.table.childrenOf(dco)) {
        final tb = (t.terminalRect ?? dco.terminalRect)?.shift(-node.topLeft);
        if (t.cls != LwObjectClass.byNameTerminal || tb == null) {
          continue;
        }
        if (tb.height >= nodeH) {
          cells.add(tb);
        } else {
          rows.add(tb);
          rowTerms.add((t, tb));
        }
      }
    }
    final black = Paint()
      ..color = _dimFor(object.oid, Colors.black)
      ..isAntiAlias = false;
    final cream = Paint()
      ..color = _dimFor(object.oid, const Color(0xFFFFFFCC))
      ..isAntiAlias = false;
    rows.sort((a, b) => a.top.compareTo(b.top));
    for (var i = 0; i + 1 < rows.length; i++) {
      if (rows[i].bottom != rows[i + 1].top) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          rect.left + rows[i].left + 1,
          rect.top + rows[i].bottom,
          (rows[i].right - rows[i].left - 2).toDouble(),
          1,
        ),
        black,
      );
    }
    for (final cell in cells) {
      final leftSide = cell.left < nodeW - cell.right;
      if (leftSide) {
        canvas.drawRect(
          Rect.fromLTRB(
            rect.left + 1,
            rect.top + 1,
            rect.left + cell.right,
            rect.bottom - 1,
          ),
          cream,
        );
        canvas.drawRect(
          Rect.fromLTWH(
            rect.left + cell.right,
            rect.top + 1,
            1,
            rect.height - 2,
          ),
          black,
        );
        final cy = rect.top + (nodeH ~/ 2);
        canvas.drawRect(Rect.fromLTWH(rect.left + 1, cy - 1.0, 6, 3), black);
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
            Rect.fromLTWH(
              rect.left + 7 + i,
              cy - 3.0 + i,
              1,
              (7 - 2 * i).toDouble(),
            ),
            black,
          );
        }
      } else {
        final rowsRight = rows.isEmpty ? cell.left : rows.first.right;
        final top = rect.top + 1;
        final h = rect.height - 2;
        canvas.drawRect(
          Rect.fromLTRB(
            rect.left + rowsRight,
            top,
            rect.left + cell.right - 1,
            top + h,
          ),
          cream,
        );
        canvas.drawRect(
          Rect.fromLTWH(rect.left + rowsRight - 1, top, 1, h),
          black,
        );
        canvas.drawRect(
          Rect.fromLTWH(rect.left + cell.left - 1, top, 1, h),
          black,
        );
        const arrowRows = [
          '...........#...',
          '.#####.....##..',
          '#.############.',
          '#.#############',
          '#.############.',
          '.#####.....##..',
          '...........#...',
        ];
        final cy = rect.top + (nodeH ~/ 2);
        final x0 = rect.left + rowsRight;
        for (var r = 0; r < arrowRows.length; r++) {
          final y = cy - 3 + r;
          final mask = arrowRows[r];
          for (var c = 0; c < mask.length; c++) {
            if (mask.codeUnitAt(c) != 0x23) continue;
            canvas.drawRect(
              Rect.fromLTWH(x0 + c.toDouble(), y.toDouble(), 1, 1),
              black,
            );
          }
        }
      }
    }
    for (final (term, tb) in rowTerms) {
      final name = term.typeName?.trim();
      if (name == null || name.isEmpty) continue;
      final elementCode = TypeKind.of(term) == TypeKind.array
          ? term.elementTypeCode
          : null;
      final rowColor = elementCode != null
          ? TypeKind.ofCode(elementCode).tint
          : TypeKind.of(term).tint;
      final cell = Rect.fromLTRB(
        rect.left + tb.left + 1,
        rect.top + tb.top,
        rect.left + tb.right - 1,
        rect.top + tb.bottom,
      );
      final run = _layoutText(
        name,
        color: _dimFor(object.oid, rowColor),
        maxLines: 1,
      );
      _paintText(canvas, run, bdCenteredTextAnchor(cell, run.size), clip: cell);
    }
  }

  void _paintPlainSolid(Canvas canvas, SceneObject object, Rect rect) {
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(2.5));
    final fill = _dimFor(
      object.oid,
      bdDecodedColor(object.content) ??
          bdDecodedColor(object.background) ??
          _objectColor(object),
    );
    canvas.drawRRect(rr, Paint()..color = fill.withValues(alpha: 0.92));
    canvas.drawRRect(
      rr,
      Paint()
        ..color = _dimFor(object.oid, Colors.black).withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  /// The arrow from a label to the object it is attached to. Its tip is the pixel where the
  /// line between the two centers enters the target's drawn box, its tail the pixel where the
  /// line from that tip to the label's center leaves the label, and the shaft runs from the
  /// tail toward the target's center, stopping short of the tip.
  void _paintAttachmentArrow(Canvas canvas, LwPaint item) {
    final target = scene.table.of(item.target);
    final box = sceneRect(item.targetRect);
    final lb = scene.table.of(item.object)?.bounds;
    if (target == null || lb == null || box.isEmpty) return;
    final targetRect = _attachmentArtRect(target, box.shift(-origin));
    final labelRect = lb.shift(-origin);
    final labelCenter = _pixelOf(labelRect.center);
    final targetCenter = _pixelOf(targetRect.center);
    final tip = _rayPixelAt(labelCenter, targetCenter, (p, d) {
      return _rayEntersRect(p, d, targetRect);
    });
    if (tip == null) return;
    final tail = _rayPixelAt(tip, labelCenter, (p, d) {
      return _rayEntersRect(p, d, labelRect);
    });
    if (tail == null) return;
    final head = tip + const Offset(0.5, 0.5);
    final foot = tail + const Offset(0.5, 0.5);
    final aim = targetCenter + const Offset(0.5, 0.5) - foot;
    if (aim.distance == 0) return;
    final along = aim / aim.distance;
    final across = Offset(-along.dy, along.dx);
    final reach =
        (head - foot).dx * along.dx +
        (head - foot).dy * along.dy -
        kAttachmentArrowShaftEnd;
    final ink = Paint()
      ..color = _dimFor(item.object.oid, Colors.black)
      ..isAntiAlias = true;
    if (reach > 0) {
      canvas.drawLine(
        foot,
        foot + along * reach,
        ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = kAttachmentArrowShaftWidth
          ..strokeCap = StrokeCap.butt,
      );
    }
    final base = head - along * kAttachmentArrowHeadLength;
    final wing = across * kAttachmentArrowHeadHalfWidth;
    final notch = base + along * kAttachmentArrowHeadNotch;
    canvas.drawPath(
      Path()
        ..moveTo(head.dx, head.dy)
        ..lineTo((base + wing).dx, (base + wing).dy)
        ..lineTo(notch.dx, notch.dy)
        ..lineTo((base - wing).dx, (base - wing).dy)
        ..close(),
      ink..style = PaintingStyle.fill,
    );
  }

  /// The box an attachment arrow aims at: the icon art stamped for a primitive, else the box
  /// the library gives.
  Rect _attachmentArtRect(SceneObject target, Rect rect) {
    final id = sceneIconId(target);
    final art = id == null ? null : primIcons[id];
    if (art == null) return rect;
    return primIconStampRect(rect, art.width, art.height, key: id);
  }

  /// The pixel holding [point], as its top-left corner.
  static Offset _pixelOf(Offset point) =>
      Offset(point.dx.floorToDouble(), point.dy.floorToDouble());

  /// The pixel where the ray from [from] through [to] crosses the box that [crossing]
  /// measures, or null when the ray never does.
  static Offset? _rayPixelAt(
    Offset from,
    Offset to,
    double? Function(Offset origin, Offset direction) crossing,
  ) {
    final span = to - from;
    if (span.distance == 0) return null;
    final direction = span / span.distance;
    final distance = crossing(from, direction);
    if (distance == null || distance < 0) return null;
    return _pixelOf(from + direction * distance);
  }

  /// How far along [direction] from [origin] the ray enters [rect].
  static double? _rayEntersRect(Offset origin, Offset direction, Rect rect) {
    var distance = double.negativeInfinity;
    if (direction.dx > 0) {
      distance = math.max(distance, (rect.left - origin.dx) / direction.dx);
    } else if (direction.dx < 0) {
      distance = math.max(distance, (rect.right - origin.dx) / direction.dx);
    }
    if (direction.dy > 0) {
      distance = math.max(distance, (rect.top - origin.dy) / direction.dy);
    } else if (direction.dy < 0) {
      distance = math.max(distance, (rect.bottom - origin.dy) / direction.dy);
    }
    return distance.isFinite ? distance : null;
  }

  void _paintCaption(Canvas canvas, SceneObject object) {
    {
      final selector = object.cls == LwObjectClass.caseSelectorLabel;
      if (selector || object.cls == LwObjectClass.textLabel) {
        String? text = selector
            ? (object.text.trim().isEmpty ? null : object.text)
            : object.text.trim();
        if (text == null || text.isEmpty) {
          String? constValue;
          var holdsText = false;
          var ancestor = scene.table.parentOf(object);
          for (var hop = 0; hop < 4 && ancestor != null; hop++) {
            if (ancestor.constant?.string != null) {
              holdsText = true;
              constValue = sceneDrawnConstText(ancestor);
              break;
            }
            ancestor = scene.table.parentOf(ancestor);
          }
          text =
              constValue ??
              (!holdsText &&
                      (scene.table.byOid[object.parentOid]?.drawn ?? false)
                  ? scene.table.parentOf(object)?.typeName
                  : null);
        }
        if (text == null || text.isEmpty) return;
        final rect = _rectOf(object);
        if (rect.width < 8 || rect.height < 8) return;
        final cellHeight = object.labelCellHeight;
        final family = bdFamilyFor(object.labelFontName);
        final faceSize = object.labelFace?.size ?? kBdUnsetFontSize;
        final fontSize = cellHeight != null
            ? bdEmForCellHeight(cellHeight)
            : faceSize < kBdUnsetFontSize
            ? bdEmForCellHeight(faceSize)
            : kBdTextSize;
        final run = _layoutText(
          text,
          color: _dimFor(
            object.oid,
            bdDecodedColor(object.foreground) ?? Colors.black,
          ),
          fontSize: fontSize,
          fontWeight: object.labelBold ? FontWeight.w700 : FontWeight.w400,
          fontFamily: family,
          maxLines: math.max(1, (rect.height / bdLineBox(fontSize)).round()),
        );
        final centered = !selector && object.labelCentered;
        _paintText(
          canvas,
          run,
          selector
              ? Offset(rect.left + 1, bdCenteredTextTop(rect, run.height))
              : centered
              ? Offset(bdCenteredLabelLeft(rect, run.width), rect.top + 1)
              : rect.topLeft + Offset(object.labelInset.toDouble(), 1),
          clip: selector
              ? Rect.fromLTRB(rect.left, rect.top, rect.right - 4, rect.bottom)
              : null,
        );
        return;
      }
      final String? text;
      if (object.role == SceneRole.structure || object.role == SceneRole.node) {
        text = null;
      } else {
        final literal = sceneDrawnConstText(object);
        final label = object.text.trim();
        text = literal ?? (label.isNotEmpty ? label : null);
      }
      if (text == null) return;
      final rect = _rectOf(object);
      if (rect.width < 26 || rect.height < 11) return;
      final textColor = _dimFor(
        object.oid,
        bdDecodedColor(object.foreground) ?? Colors.black,
      );
      final run = _layoutText(text, color: textColor, maxLines: 1);
      _paintText(
        canvas,
        run,
        rect.topLeft + Offset(object.labelInset.toDouble(), 1),
        clip: rect.deflate(1),
      );
    }
  }

  late final List<(Rect, SceneObject)> _iconNodes = [
    for (final o in objects)
      if (sceneIconId(o, scene: scene.table) != null) (_rectOf(o), o),
  ];

  (Rect, SceneObject)? _artBox(Rect? anchor) {
    if (anchor == null) return null;
    final box = anchor.shift(-origin);
    for (final node in _iconNodes) {
      if (node.$1 == box) return node;
    }
    return null;
  }

  Rect? _inkRect(Rect box, SceneObject object) {
    final id = sceneIconId(object, scene: scene.table);
    final art = id == null ? null : primIcons[id];
    final ink = art?.inkBounds;
    if (art == null || ink == null) return null;
    return ink.shift(
      primIconStampRect(box, art.width, art.height, key: id).topLeft,
    );
  }

  int? _inkEdgeAt(SceneObject object, bool horizontal, Offset p, int sign) =>
      primIconInkEdge(
        object,
        horizontal: horizontal,
        cross: (horizontal ? p.dy + origin.dy : p.dx + origin.dx).floor(),
        sign: sign,
        scene: scene.table,
      );

  void _meetArt(LwObject wire, List<List<Offset>> legs) {
    final ends = [
      for (final t in wire.wire!.terminals)
        if (t != null) t,
    ];
    if (legs.length != 1 || legs.single.length < 2 || ends.length < 2) {
      return;
    }
    final leg = legs.single;
    final at = leg.length - 1;
    final p = leg[at], q = leg[at - 1];
    final horizontal = p.dy == q.dy;
    if (!horizontal && p.dx != q.dx) return;
    final d = (horizontal ? p.dx - q.dx : p.dy - q.dy).sign.toInt();
    if (d == 0) return;
    final node = _artBox(sceneAnchor(ends.last));
    if (node == null) return;
    final (box, object) = node;
    final along = horizontal ? p.dx : p.dy;
    final lo = horizontal ? box.left : box.top;
    final hi = (horizontal ? box.right : box.bottom) - 1;
    final cross = horizontal ? p.dy : p.dx;
    if (cross < (horizontal ? box.top : box.left) ||
        cross >= (horizontal ? box.bottom : box.right) ||
        along <= lo ||
        along >= hi) {
      return;
    }
    final edge = _inkEdgeAt(object, horizontal, p, d);
    final ink = _inkRect(box, object) ?? box;
    final target = edge != null
        ? edge - (horizontal ? origin.dx : origin.dy)
        : horizontal
        ? ink.center.dx
        : ink.center.dy;
    leg[at] = horizontal ? Offset(target, p.dy) : Offset(p.dx, target);
  }

  ({Color color, bool disabled, bool errorBraid}) _wireInk(
    LwPaint item,
    LwObject wire,
    SceneObject object,
  ) {
    final painted = item.color;
    var color = painted.kind == LwColorKind.rgb
        ? Color.fromARGB(0xFF, painted.red, painted.green, painted.blue)
        : wire.wire!.broken
        ? kBdBrokenWireColor
        : kBdWireColor;
    final errorBraid =
        measuredWireStyle(wire) == WireStyle.braid &&
        painted.kind == LwColorKind.rgb &&
        color.toARGB32() & _rgbMask == _errorClusterRgb;
    final wireDisabled = object.disabled;
    if (wireDisabled) color = bdDimDisabled(color);
    return (color: color, disabled: wireDisabled, errorBraid: errorBraid);
  }

  void _drawSceneWire(
    Canvas canvas,
    LwPaint item,
    SceneObject object,
    List<_BdWireSeg> drawn,
  ) {
    final wire = item.object;
    final style = wireStyle(wire);
    final (:color, disabled: _, :errorBraid) = _wireInk(item, wire, object);
    final legs = <List<Offset>>[];
    final junctions = {
      for (final point in wire.wire!.junctions) scenePoint(point) - origin,
    };
    for (final segment in wire.wire!.segments) {
      final from = scenePoint(segment.from) - origin;
      final to = scenePoint(segment.to) - origin;
      if (legs.isEmpty || legs.last.last != from) {
        legs.add([from]);
      }
      legs.last.add(to);
    }
    legs.removeWhere((leg) => leg.every((p) => p == leg.first));
    if (junctions.isEmpty) _meetArt(wire, legs);
    final fill = _solidNoAa(color);
    _strokeWireLegs(
      canvas,
      fill,
      style,
      legs,
      junctions.toList(),
      drawn,
      errorBraid: errorBraid,
    );
    for (final junction in junctions) {
      _drawWireJunctionDot(
        canvas,
        junction,
        fill,
        bdWireStrokeBand(style),
        style: style,
        errorBraid: errorBraid,
      );
    }
  }

  void _strokeWireLegs(
    Canvas canvas,
    Paint fill,
    WireStyle style,
    List<List<Offset>> legs,
    List<Offset> junctions,
    List<_BdWireSeg> drawn, {
    required bool errorBraid,
  }) {
    final (bandLo, bandHi) = bdWireStrokeBand(style);
    final mine = <_BdWireSeg>[];
    for (final leg in legs) {
      for (var segmentIndex = 1; segmentIndex < leg.length; segmentIndex++) {
        final start = leg[segmentIndex - 1], end = leg[segmentIndex];
        if (start == end) continue;
        final horizontal = start.dy == end.dy;
        var runLo =
            (horizontal
                    ? math.min(start.dx, end.dx)
                    : math.min(start.dy, end.dy))
                .floor();
        var runHi =
            (horizontal
                    ? math.max(start.dx, end.dx)
                    : math.max(start.dy, end.dy))
                .floor();
        final cross = (horizontal ? start.dy : start.dx).floor();
        if (const {
              WireStyle.solid1px,
              WireStyle.solid2px,
              WireStyle.dotted,
              WireStyle.zigzag,
              WireStyle.chainLink,
              WireStyle.chainLinkWide,
            }.contains(style) ||
            (style == WireStyle.braid && horizontal)) {
          for (final neighbor in [
            if (segmentIndex >= 2) leg[segmentIndex - 2],
            if (segmentIndex + 1 < leg.length) leg[segmentIndex + 1],
          ]) {
            final nCross = (horizontal ? neighbor.dx : neighbor.dy).floor();
            if (nCross + bandLo < runLo) runLo = nCross + bandLo;
            if (nCross + bandHi > runHi) runHi = nCross + bandHi;
          }
        }
        if (style == WireStyle.braid && !horizontal) {
          for (final neighbor in [
            if (segmentIndex >= 2) leg[segmentIndex - 2],
            if (segmentIndex + 1 < leg.length) leg[segmentIndex + 1],
          ]) {
            final nCross = (horizontal ? neighbor.dx : neighbor.dy).floor();
            if ((nCross - runLo).abs() <= 1) runLo = nCross + 2;
            if ((runHi - nCross).abs() <= 1) runHi = nCross - 2;
          }
        }
        if (style == WireStyle.braid && horizontal) {
          for (final (vertex, other) in [
            if (segmentIndex >= 2) (start, end),
            if (segmentIndex + 1 < leg.length) (end, start),
          ]) {
            final bendX = vertex.dx.floor();
            final farX = bendX - (other.dx > vertex.dx ? 1 : -1);
            final isJunction = junctions.any(
              (junction) =>
                  junction.dx.floor() == bendX && junction.dy.floor() == cross,
            );
            if (!isJunction) {
              canvas.drawRect(
                Rect.fromLTWH(farX * 1.0, cross * 1.0, 1, 1),
                fill,
              );
            }
          }
        }
        final gaps = <(int, int)>[];
        for (final earlier in drawn) {
          if (earlier.horizontal == horizontal) continue;
          if (earlier.bandLo > runLo &&
              earlier.bandHi < runHi &&
              cross + bandLo > earlier.lo &&
              cross + bandHi < earlier.hi) {
            gaps.add((earlier.bandLo - 1, earlier.bandHi + 1));
          }
        }
        _strokeSegment(
          canvas,
          fill,
          style,
          horizontal,
          runLo,
          runHi,
          cross,
          gaps,
          errorBraid: errorBraid,
        );
        mine.add((
          horizontal: horizontal,
          lo: runLo,
          hi: runHi,
          bandLo: cross + bandLo,
          bandHi: cross + bandHi,
        ));
      }
    }
    drawn.addAll(mine);
  }

  void _drawFlatSequenceBorder(Canvas canvas, Rect rect, SceneObject seq) {
    final black = _dimFor(seq.oid, Colors.black);
    final gray = _dimFor(
      seq.oid,
      bdDecodedColor(seq.chrome) ?? const Color(0xFFDDDDDD),
    );
    final blackFill = _solidNoAa(black);
    final grayFill = _solidNoAa(gray);
    final whiteFill = _solidNoAa(Colors.white);
    void px(Paint paint, double x, double y, [double w = 1, double h = 1]) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint);
    }

    final l = rect.left, t = rect.top, r = rect.right, b = rect.bottom;
    final w = rect.width;
    for (final top in [true, false]) {
      final y0 = top ? t : b - 10;
      final rows = top
          ? [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
          : [9, 8, 7, 6, 5, 4, 3, 2, 1, 0];
      px(blackFill, l, y0 + rows[0], w);
      px(grayFill, l, y0 + rows[1], w);
      px(grayFill, l, y0 + rows[8], w);
      px(blackFill, l, y0 + rows[9], w);
      for (final holeRow in [rows[2], rows[7]]) {
        px(grayFill, l, y0 + holeRow, w);
      }
      for (final sideRow in [rows[3], rows[4], rows[5], rows[6]]) {
        px(grayFill, l, y0 + sideRow, w);
      }
      for (var hx = 9.0; hx + 6 <= w; hx += 12) {
        for (final holeRow in [rows[2], rows[7]]) {
          px(blackFill, l + hx, y0 + holeRow, 6);
        }
        for (final sideRow in [rows[3], rows[4], rows[5], rows[6]]) {
          px(blackFill, l + hx, y0 + sideRow);
          px(whiteFill, l + hx + 1, y0 + sideRow, 4);
          px(blackFill, l + hx + 5, y0 + sideRow);
        }
      }
    }
    final innerTop = t + 10, innerBottom = b - 10;
    final sideH = innerBottom - innerTop;
    if (sideH > 0) {
      px(grayFill, l + 2, t + 1, 3, b - t - 2);
      px(blackFill, l + 5, innerTop, 1, sideH);
      px(blackFill, r - 6, innerTop, 1, sideH);
      px(grayFill, r - 5, t + 1, 3, b - t - 2);
      for (var y = t + 1; y < b - 1; y++) {
        final grayFirst = (((y + origin.dy).round() + 1) ~/ 2).isOdd;
        px(grayFirst ? grayFill : blackFill, l, y.toDouble());
        px(grayFirst ? blackFill : grayFill, l + 1, y.toDouble());
        px(grayFirst ? blackFill : grayFill, r - 2, y.toDouble());
        px(grayFirst ? grayFill : blackFill, r - 1, y.toDouble());
      }
      for (final top in [true, false]) {
        final holeTop = top ? t + 3 : b - 7;
        final capTop = top ? t + 2 : b - 8;
        px(whiteFill, l + 1, holeTop, 1, 4);
        px(blackFill, l + 2, capTop, 1, 6);
        px(blackFill, l + 1, capTop, 2);
        px(blackFill, l + 1, capTop + 5, 2);
        px(whiteFill, r - 4, holeTop, 3, 4);
        px(blackFill, r - 5, capTop, 1, 6);
        px(blackFill, r - 5, capTop, 4);
        px(blackFill, r - 5, capTop + 5, 4);
      }
      var cum = 0.0;
      final frames = [
        for (final f in seq.structure!.frames)
          if (scene.table.parentOf(scene.table.objects[f])?.bounds
              case final b?)
            b,
      ];
      for (var i = 0; i + 1 < frames.length; i++) {
        cum += frames[i].width;
        px(blackFill, l + cum - 6, innerTop, 1, sideH);
        px(grayFill, l + cum - 5, innerTop - 1, 5, sideH + 2);
        px(blackFill, l + cum, innerTop, 1, sideH);
      }
    }
  }

  void _drawArrayConstantShell(Canvas canvas, SceneObject shell) {
    final children = scene.table.childrenOf(shell).toList();
    var elementType = TypeKind.unknown;
    SceneObject? element;
    for (final c in children) {
      if (c.cls != LwObjectClass.numeric) continue;
      if (TypeKind.of(c).known) elementType = TypeKind.of(c);
      if (c.bounds != null &&
          (element == null || c.bounds!.right > element.bounds!.right)) {
        element = c;
      }
    }
    final tint = _dimFor(shell.oid, elementType.tint);
    final fill = _solidNoAa(tint);
    void border(Rect b) {
      final l = b.left - origin.dx;
      final t = b.top - origin.dy;
      final w = b.width;
      final h = b.height;
      if (w <= 0 || h <= 0) return;
      canvas.drawRect(Rect.fromLTWH(l, t, w, 1), fill);
      canvas.drawRect(Rect.fromLTWH(l, t + h - 1, w, 1), fill);
      canvas.drawRect(Rect.fromLTWH(l, t, 1, h), fill);
      canvas.drawRect(Rect.fromLTWH(l + w - 1, t, 1, h), fill);
    }

    bool contains(Rect outer, Rect inner) =>
        outer.left <= inner.left &&
        outer.top <= inner.top &&
        outer.right >= inner.right &&
        outer.bottom >= inner.bottom;
    final firstShown = scene.table.parentOf(shell)?.constant?.firstShown ?? 0;
    final white = _solidNoAa(Colors.white);
    for (final b in scene.table.shellWraps[shell.oid] ?? const <Rect>[]) {
      canvas.drawRect(b.shift(-origin), white);
      border(b);
    }
    for (final c in children) {
      final b = c.bounds;
      if (c.cls == LwObjectClass.numeric &&
          b != null &&
          !identical(c, element)) {
        for (final part in scene.table.childrenOf(c)) {
          final pb = part.bounds;
          if (pb == null) continue;
          if (part.cls == LwObjectClass.controlPart ||
              part.cls == LwObjectClass.chrome) {
            border(pb);
          }
          if (part.cls == LwObjectClass.chrome &&
              pb.width >= 10 &&
              pb.height >= 12) {
            final indexText = '$firstShown';
            final run = _layoutText(
              indexText,
              color: _dimFor(shell.oid, Colors.black),
              maxLines: 1,
            );
            _paintText(
              canvas,
              run,
              Offset(
                pb.left + 2 - origin.dx,
                bdCenteredTextTop(pb.shift(-origin), run.height),
              ),
            );
          }
          if (part.cls == LwObjectClass.controlPart) {
            final up = pb.top == b.top;
            final cx = pb.left + 3 - origin.dx;
            for (var i = 0; i < 4; i++) {
              final half = [0, 1, 1, 2][i];
              final row = up ? pb.top + 2 + i : pb.bottom - 4 - i;
              canvas.drawRect(
                Rect.fromLTWH(cx - half, row - origin.dy, 2.0 * half + 1, 1),
                fill,
              );
            }
          }
        }
      }
    }
    if (element == null) return;
    final cell = element.bounds!;
    final cellW = cell.width.toInt(), cellH = cell.height.toInt();
    if (cellW <= 0 || cellH <= 0) return;
    var grid = cell;
    var gridArea = double.infinity;
    for (final c in children) {
      final b = c.bounds;
      if (c.cls != LwObjectClass.chrome || b == null || !contains(b, cell)) {
        continue;
      }
      final area = b.width * b.height;
      if (area < gridArea) {
        grid = b;
        gridArea = area;
      }
    }
    final cols = math.max(1, grid.width.toInt() ~/ cellW);
    final rows = math.max(1, grid.height.toInt() ~/ cellH);
    final constant = scene.table.parentOf(shell)?.constant;
    final values = sceneArrayNumbers(constant);
    final dims = sceneArrayDims(constant);
    final format = constant?.format;
    final marker = kBdRadixMarkerGlyphs[formatConversion(format)];
    var radixDx = 2, radixDy = 3;
    for (final part in scene.table.childrenOf(element)) {
      if (part.cls == LwObjectClass.controlPart && part.bounds != null) {
        radixDx = (part.bounds!.left - cell.left).toInt();
        radixDy = (part.bounds!.top - cell.top).toInt();
      }
    }
    final windowStart = dims != null && dims.length >= 2 ? 0 : firstShown;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final index = dims != null && dims.length >= 2
            ? j * dims.last + i
            : windowStart + i + j;
        final value =
            values != null &&
                index < values.length &&
                (dims == null || dims.length < 2 || i < dims.last)
            ? values[index]
            : null;
        _drawArrayCell(
          canvas,
          shellOid: shell.oid,
          cell: Rect.fromLTWH(
            grid.left + i * cellW - origin.dx,
            grid.top + j * cellH - origin.dy,
            cellW.toDouble(),
            cellH.toDouble(),
          ),
          tint: tint,
          value: value,
          empty: values != null && value == null,
          format: format,
          marker: marker,
          radixDx: radixDx,
          radixDy: radixDy,
        );
      }
    }
  }

  void _drawArrayCell(
    Canvas canvas, {
    required int shellOid,
    required Rect cell,
    required Color tint,
    required num? value,
    required bool empty,
    required String? format,
    required (int, int, List<String>)? marker,
    required int radixDx,
    required int radixDy,
  }) {
    final outer = Rect.fromLTRB(
      cell.left - 1,
      cell.top - 1,
      cell.right + 1,
      cell.bottom + 1,
    );
    canvas.drawRect(outer, Paint()..color = Colors.white);
    final ringFill = _solidNoAa(empty ? bdDimDisabled(tint) : tint);
    canvas.drawRect(
      Rect.fromLTWH(outer.left, outer.top, outer.width, 3),
      ringFill,
    );
    canvas.drawRect(
      Rect.fromLTWH(outer.left, outer.bottom - 3, outer.width, 3),
      ringFill,
    );
    canvas.drawRect(
      Rect.fromLTWH(outer.left, outer.top, 3, outer.height),
      ringFill,
    );
    canvas.drawRect(
      Rect.fromLTWH(outer.right - 3, outer.top, 3, outer.height),
      ringFill,
    );
    if (empty) {
      final pure = _solidNoAa(tint);
      canvas.drawRect(
        Rect.fromLTWH(outer.left, outer.top, outer.width, 1),
        pure,
      );
      canvas.drawRect(
        Rect.fromLTWH(outer.left, outer.bottom - 1, outer.width, 1),
        pure,
      );
      canvas.drawRect(
        Rect.fromLTWH(outer.left, outer.top, 1, outer.height),
        pure,
      );
      canvas.drawRect(
        Rect.fromLTWH(outer.right - 1, outer.top, 1, outer.height),
        pure,
      );
    }
    if (marker != null && (value != null || empty)) {
      final (gx, gy, glyphRows) = marker;
      final ink = _solidNoAa(empty ? bdDimDisabled(tint) : tint);
      for (var r = 0; r < glyphRows.length; r++) {
        for (var c = 0; c < glyphRows[r].length; c++) {
          if (glyphRows[r].codeUnitAt(c) != 0x23) continue;
          canvas.drawRect(
            Rect.fromLTWH(
              cell.left + radixDx + gx + c,
              cell.top + radixDy + gy + r,
              1,
              1,
            ),
            ink,
          );
        }
      }
    }
    final text = value != null
        ? formatConstantValue(value, format)
        : empty
        ? '0'
        : null;
    if (text == null || cell.width < 10 || cell.height < 12) return;
    final ink = _dimFor(
      shellOid,
      empty ? bdDimDisabled(Colors.black) : Colors.black,
    );
    final run = _layoutText(text, color: ink, maxLines: 1);
    _paintText(
      canvas,
      run,
      Offset(
        cell.left + (marker != null ? 9 : 3),
        bdCenteredTextTop(cell, run.height),
      ),
      clip: cell,
    );
  }

  void _drawWireJunctionDot(
    Canvas canvas,
    Offset center,
    Paint fill,
    (int, int) band, {
    WireStyle? style,
    bool errorBraid = false,
  }) {
    final cx = center.dx.floorToDouble();
    final cy = center.dy.floorToDouble();
    final ox = origin.dx.round(), oy = origin.dy.round();
    final (bandLo, bandHi) = band;
    if (style == WireStyle.braid) {
      if (errorBraid) {
        final olive = _solidNoAa(const Color(0xFF7F7F00));
        final yellow = _solidNoAa(const Color(0xFFFFFF00));
        final black = _solidNoAa(Colors.black);
        const rows = ['o###o', '###W#', 'WWWWW', 'WWWWW', 'o###o', '.ooo.'];
        for (var r = 0; r < rows.length; r++) {
          for (var c = 0; c < 5; c++) {
            final ch = rows[r][c];
            if (ch == '.') continue;
            final x = (cx + ox - 2 + c).toInt(), y = (cy + oy - 2 + r).toInt();
            final paint = ch == 'o'
                ? olive
                : ch == '#'
                ? black
                : ((x + y + 1) % 4 < 2 ? yellow : black);
            canvas.drawRect(Rect.fromLTWH(cx - 2 + c, cy - 2 + r, 1, 1), paint);
          }
        }
      } else {
        final white = _solidNoAa(Colors.white);
        const taper = [
          '...###...',
          '..#####..',
          '#########',
          '.........',
          '#########',
          '..#####..',
          '...###...',
        ];
        for (var r = 0; r < taper.length; r++) {
          final dy = r - 3;
          for (var c = 0; c < 9; c++) {
            if (taper[r][c] == '.') continue;
            final dx = c - 4;
            final x = (cx + ox + dx).toInt(), y = (cy + oy + dy).toInt();
            final flank = dy == -1 || dy == 1;
            final hole = flank && dx.abs() <= 1 && (x + y) % 4 % 3 == 0;
            canvas.drawRect(
              Rect.fromLTWH(cx + dx, cy + dy, 1, 1),
              hole ? white : fill,
            );
          }
        }
      }
      return;
    }
    final cycle = style == null ? null : kBdWireStrokeCycles[style];
    final phaseBase = style == null ? null : kBdWireCyclePhase[style];
    final capture = this.style.wireCycleOffset;
    bool punched(int cxp, int cyp) {
      final x = cxp + ox, y = cyp + oy;
      if (style == WireStyle.dotted || style == WireStyle.dottedAlternating) {
        return (x + y).isOdd;
      }
      if (cycle == null || phaseBase == null || cycle.length != 4) {
        return false;
      }
      return (x + (((y + capture.y) & 1) << 1) + phaseBase + capture.x) % 4 ==
          0;
    }

    final diamond =
        style == WireStyle.solid2px ||
        (bandLo == -1 && bandHi == 0 && cycle != null && cycle.length == 4);
    if (!diamond) {
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          if (dx.abs() == 2 && dy.abs() == 2) continue;
          final x = (cx + dx).toInt(), y = (cy + dy).toInt();
          if (style != WireStyle.solid1px && punched(x, y)) continue;
          canvas.drawRect(Rect.fromLTWH(cx + dx, cy + dy, 1, 1), fill);
        }
      }
      return;
    }
    for (var dy = bandLo - 2; dy <= bandHi + 2; dy++) {
      final outside = dy < bandLo
          ? bandLo - dy
          : dy > bandHi
          ? dy - bandHi
          : 0;
      final reach = 2 - outside;
      final left = cx + bandLo - reach;
      final width = bandHi - bandLo + 1 + 2 * reach;
      if (style == WireStyle.solid2px) {
        canvas.drawRect(
          Rect.fromLTWH(left, cy + dy, width.toDouble(), 1),
          fill,
        );
        continue;
      }
      for (var i = 0; i < width; i++) {
        final x = (left + i).toInt(), y = (cy + dy).toInt();
        final dx = x - cx.toInt();
        bool hole;
        if (dy >= bandLo && dy <= bandHi) {
          hole = dx >= -2 && dx <= 1 && punched(x, y);
        } else if (dy == bandLo - 1 || dy == bandHi + 1) {
          hole = dx >= bandLo && dx <= bandHi && punched(x, y);
        } else {
          hole = false;
        }
        if (hole) continue;
        canvas.drawRect(Rect.fromLTWH(left + i, cy + dy, 1, 1), fill);
      }
    }
  }

  void _strokeSegment(
    Canvas canvas,
    Paint fill,
    WireStyle style,
    bool horizontal,
    int lo,
    int hi,
    int cross,
    List<(int, int)> gaps, {
    bool errorBraid = false,
  }) {
    gaps.sort((x, y) => x.$1.compareTo(y.$1));
    var v = lo;
    for (final (gLo, gHi) in [...gaps, (hi + 1, hi + 1)]) {
      final end = math.min(hi, gLo - 1);
      if (v <= end) {
        _strokeRun(
          canvas,
          fill,
          style,
          horizontal,
          v,
          end,
          cross,
          errorBraid: errorBraid,
        );
      }
      if (gHi + 1 > v) v = gHi + 1;
    }
  }

  void _strokeRun(
    Canvas canvas,
    Paint fill,
    WireStyle style,
    bool horizontal,
    int lo,
    int hi,
    int cross, {
    bool errorBraid = false,
  }) {
    final ox = origin.dx.round(), oy = origin.dy.round();
    final captureX = this.style.wireCycleOffset.x;
    Rect px(int along, int band) => horizontal
        ? Rect.fromLTWH(along.toDouble(), (cross + band).toDouble(), 1, 1)
        : Rect.fromLTWH((cross + band).toDouble(), along.toDouble(), 1, 1);
    Rect span(int bandLo, int bandHi) => horizontal
        ? Rect.fromLTRB(
            lo.toDouble(),
            (cross + bandLo).toDouble(),
            hi + 1.0,
            cross + bandHi + 1.0,
          )
        : Rect.fromLTRB(
            (cross + bandLo).toDouble(),
            lo.toDouble(),
            cross + bandHi + 1.0,
            hi + 1.0,
          );
    (int, int) abs(int along, int band) {
      final canvasX = horizontal ? along : cross + band;
      final canvasY = horizontal ? cross + band : along;
      return (canvasX + ox, canvasY + oy);
    }

    bool stringTextureInk(int x, int y) =>
        (x + ((y & 1) << 1) + captureX) % 4 != 0;

    bool braidTextureInk(int x, int y) {
      final m = (x + y) % 4;
      return m == 1 || m == 2;
    }

    switch (style) {
      case WireStyle.solid1px:
        canvas.drawRect(span(0, 0), fill);
      case WireStyle.solid2px:
        canvas.drawRect(span(-1, 0), fill);
      case WireStyle.hollowDouble:
        canvas.drawRect(span(-1, -1), fill);
        canvas.drawRect(span(1, 1), fill);
      case WireStyle.broken:
        for (var v = lo; v <= hi; v++) {
          final (x, y) = abs(v, 0);
          if ((x + y) % _brokenDashCycle < _brokenDashCycle ~/ 2) {
            canvas.drawRect(px(v, 0), fill);
          }
        }
      case WireStyle.dotted:
        for (var v = lo; v <= hi; v++) {
          final (x, y) = abs(v, 0);
          if ((x + y).isEven) canvas.drawRect(px(v, 0), fill);
        }
      case WireStyle.dottedAlternating:
        for (var v = lo; v <= hi; v++) {
          for (final band in const [-1, 0]) {
            final (x, y) = abs(v, band);
            if ((x + y).isEven) canvas.drawRect(px(v, band), fill);
          }
        }
      case WireStyle.zigzag || WireStyle.chainLink || WireStyle.chainLinkWide:
        final (bandLo, bandHi) = switch (style) {
          WireStyle.zigzag => (-1, 0),
          WireStyle.chainLink => (-1, 1),
          _ => (-2, 1),
        };
        for (var v = lo; v <= hi; v++) {
          for (var band = bandLo; band <= bandHi; band++) {
            final (x, y) = abs(v, band);
            if (stringTextureInk(x, y)) canvas.drawRect(px(v, band), fill);
          }
        }
      case WireStyle.braid when errorBraid:
        final olive = _solidNoAa(const Color(0xFF7F7F00));
        final yellow = _solidNoAa(const Color(0xFFFFFF00));
        final black = _solidNoAa(Colors.black);
        canvas.drawRect(span(-1, -1), olive);
        canvas.drawRect(span(1, 1), olive);
        for (var v = lo; v <= hi; v++) {
          final (x, y) = abs(v, 0);
          canvas.drawRect(px(v, 0), braidTextureInk(x, y) ? black : yellow);
        }
      case WireStyle.braid:
        canvas.drawRect(span(-1, -1), fill);
        canvas.drawRect(span(1, 1), fill);
        for (var v = lo; v <= hi; v++) {
          final (x, y) = abs(v, 0);
          final ink = horizontal
              ? (x + ((y & 1) << 1) + captureX) % 4 >= 2
              : braidTextureInk(x, y);
          if (ink) canvas.drawRect(px(v, 0), fill);
        }
      case WireStyle.braidWide:
        canvas.drawRect(span(-2, -2), fill);
        canvas.drawRect(span(1, 1), fill);
        for (var v = lo; v <= hi; v++) {
          for (final band in const [-1, 0]) {
            final (x, y) = abs(v, band);
            if (braidTextureInk(x, y)) canvas.drawRect(px(v, band), fill);
          }
        }
      default:
        final cycle = horizontal ? kBdWireStrokeCycles[style] : null;
        if (cycle == null) {
          canvas.drawRect(span(0, 0), fill);
          return;
        }
        for (var v = lo; v <= hi; v++) {
          final (x, y) = abs(v, 0);
          final mask = cycle[(x + ((y & 1) << 1) + 1) % cycle.length];
          for (var bit = 0; bit < 5; bit++) {
            if ((mask >> bit) & 1 != 0) {
              canvas.drawRect(px(v, bit - 2), fill);
            }
          }
        }
    }
  }

  static Paint _solidNoAa(Color color) => Paint()
    ..color = color
    ..isAntiAlias = false;

  void _drawEventStructureBorder(Canvas canvas, Rect rect, int oid) {
    final l = rect.left.round(), t = rect.top.round();
    final w = rect.width.round(), h = rect.height.round();
    if (w <= 2 * kBdEventBand + 2 || h <= 2 * kBdEventBand + 2) {
      return;
    }
    final field = <double>[], stripes = <double>[];
    void cell(int i, int j) {
      final on =
          (i + j - kBdEventStripePhase) % kBdEventStripePeriod <
          kBdEventStripeWidth;
      (on ? stripes : field)
        ..add(l + i + 0.5)
        ..add(t + j + 0.5);
    }

    for (var j = 1; j < h - 1; j++) {
      final inBand = j <= kBdEventBand || j >= h - 1 - kBdEventBand;
      for (var i = 1; i < w - 1; i++) {
        if (inBand || i <= kBdEventBand || i >= w - 1 - kBdEventBand) {
          cell(i, j);
        }
      }
    }
    _drawCellPoints(canvas, field, _dimFor(oid, kBdEventField));
    _drawCellPoints(canvas, stripes, _dimFor(oid, kBdEventStripe));
    final black = _solidNoAa(_dimFor(oid, Colors.black));
    void frame(Rect r) {
      canvas
        ..drawRect(Rect.fromLTWH(r.left, r.top, r.width, 1), black)
        ..drawRect(Rect.fromLTWH(r.left, r.bottom - 1, r.width, 1), black)
        ..drawRect(Rect.fromLTWH(r.left, r.top, 1, r.height), black)
        ..drawRect(Rect.fromLTWH(r.right - 1, r.top, 1, r.height), black);
    }

    final outer = Rect.fromLTWH(
      l.toDouble(),
      t.toDouble(),
      w.toDouble(),
      h.toDouble(),
    );
    frame(outer);
    frame(
      Rect.fromLTRB(
        outer.left + kBdEventBand + 1,
        outer.top + kBdEventBand + 1,
        outer.right - kBdEventBand - 1,
        outer.bottom - kBdEventBand - 1,
      ),
    );
  }

  static void _drawCellPoints(
    Canvas canvas,
    List<double> centers,
    Color color,
  ) {
    if (centers.isEmpty) return;
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.fromList(centers),
      Paint()
        ..color = color
        ..isAntiAlias = false
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.square,
    );
  }

  static void _stampBitmap(
    Canvas canvas,
    Paint paint,
    List<String> rows,
    double left,
    double top, {
    String on = '#',
  }) {
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < rows[y].length; x++) {
        if (rows[y][x] != on) continue;
        canvas.drawRect(Rect.fromLTWH(left + x, top + y, 1, 1), paint);
      }
    }
  }

  void _drawBorderTerminalChrome(
    Canvas canvas,
    Rect t,
    LwTerminalHolderRole? role,
    LwPaintFlags flags,
    Color wireColor,
  ) {
    final disabled = flags.disabled;
    final ringColor = disabled ? kBdDisabledChromeGray : kBdTunnelBorder;
    final creamColor = disabled
        ? bdDimDisabled(kBdTerminalFill)
        : kBdTerminalFill;
    final noAa = _solidNoAa(wireColor);
    if (role == LwTerminalHolderRole.tunnel ||
        role == LwTerminalHolderRole.sequenceTunnel ||
        role == LwTerminalHolderRole.frameTunnel) {
      {
        if (flags.hollow) {
          canvas.drawRect(t, _solidNoAa(creamColor));
          if (t.width == 9 && t.height == 9) {
            const ring = ['xx.xx', 'x...x', 'x...x', 'x...x', 'xx.xx'];
            _stampBitmap(canvas, noAa, ring, t.left + 2, t.top + 2, on: 'x');
          }
        } else {
          canvas.drawRect(t, noAa);
          if (flags.centerDot && t.width >= 7 && t.height >= 7) {
            final cx = t.left + (t.width - 3) / 2;
            final cy = t.top + (t.height - 3) / 2;
            canvas.drawRect(
              Rect.fromLTWH(cx, cy, 3, 3),
              _solidNoAa(Colors.white),
            );
            canvas.drawRect(Rect.fromLTWH(cx + 1, cy + 1, 1, 1), noAa);
          }
        }
        canvas.drawRect(
          Rect.fromLTRB(
            t.left + 0.5,
            t.top + 0.5,
            t.right - 0.5,
            t.bottom - 0.5,
          ),
          Paint()
            ..color = ringColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..isAntiAlias = false,
        );
      }
    } else if (role == LwTerminalHolderRole.shiftLeft ||
        role == LwTerminalHolderRole.shiftRight) {
      {
        canvas.drawRect(t, noAa);
        canvas.drawRect(t.deflate(2), _solidNoAa(creamColor));
        if (t.width == 16 && t.height == 12) {
          final down = role == LwTerminalHolderRole.shiftLeft;
          for (var i = 0; i < 5; i++) {
            final width = down ? 10 - 2 * i : 2 + 2 * i;
            final row = (down ? 2 + i : 1 + i).toDouble();
            canvas.drawRect(
              Rect.fromLTWH(
                t.left + 2 + (12 - width) / 2,
                t.top + 2 + row,
                width.toDouble(),
                1,
              ),
              noAa,
            );
          }
        }
      }
    } else if (role == LwTerminalHolderRole.selector) {
      {
        canvas.drawRect(t, noAa);
        canvas.drawRect(t.deflate(1), _solidNoAa(creamColor));
        if (t.width == 8 && t.height == 12) {
          const glyph = [
            '......',
            '..xx..',
            '.x..x.',
            '....x.',
            '...x..',
            '..x...',
            '..x...',
            '......',
            '..x...',
            '......',
          ];
          _stampBitmap(canvas, noAa, glyph, t.left + 1, t.top + 1, on: 'x');
        }
      }
    }
  }

  static const _kWhileCornerTL = [
    '.....#',
    '..####',
    '.#####',
    '.#####',
    '.#####',
    '######',
  ];
  static const _kWhileCornerTR = [
    '....##',
    '...###',
    '.#####',
    '.#####',
    '.#####',
    '######',
  ];
  static const _kWhileCornerBL = [
    '.....#',
    '..####',
    '..####',
    '.#####',
    '######',
    '######',
  ];

  static const _kWhileArrow = [
    '.........',
    '.........',
    '.########',
    '..#######',
    '#########',
    '#########',
    '#########',
    '#########',
    '#########',
    '#####...#',
  ];

  void _drawWhileLoopBand(
    Canvas canvas,
    Rect rect,
    Color? tint, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    final gray = tint ?? dim(style.whileBandGray);
    final l = rect.left.round(), t = rect.top.round();
    final r = rect.right.round(), b = rect.bottom.round();
    const band = _kWhileBand;
    final aw = _kWhileArrow.first.length, ah = _kWhileArrow.length;
    final ax0 = r - aw, ay0 = b - ah;

    final pts = <double>[];
    void add(int x, int y) => pts
      ..add(x + 0.5)
      ..add(y + 0.5);

    void cell(int x, int y) {
      final dt = y - t, db = b - 1 - y;
      final dl = x - l, dr = r - 1 - x;
      if (x >= ax0 && y >= ay0) return;
      bool gray1;
      if (dt < band && dl < band) {
        gray1 = _kWhileCornerTL[dt][dl] == '#';
      } else if (dt < band && dr < band) {
        gray1 = _kWhileCornerTR[dt][dr] == '#';
      } else if (db < band && dl < band) {
        gray1 = _kWhileCornerBL[db][dl] == '#';
      } else {
        gray1 = true;
      }
      if (gray1) add(x, y);
    }

    final bandBottom = math.max(b - band, t + band);
    for (var y = t; y < math.min(t + band, b); y++) {
      for (var x = l; x < r; x++) {
        cell(x, y);
      }
    }
    for (var y = bandBottom; y < b; y++) {
      for (var x = l; x < r; x++) {
        cell(x, y);
      }
    }
    for (var y = t + band; y < bandBottom; y++) {
      for (var x = l; x < math.min(l + band, r); x++) {
        cell(x, y);
      }
      for (var x = math.max(r - band, l + band); x < r; x++) {
        cell(x, y);
      }
    }
    for (var ry = 0; ry < ah; ry++) {
      for (var rx = 0; rx < aw; rx++) {
        if (_kWhileArrow[ry][rx] == '#') add(ax0 + rx, ay0 + ry);
      }
    }
    _drawCellPoints(canvas, pts, gray);
  }

  static const _kWhileBand = 6;

  void _drawForLoopBorder(Canvas canvas, Rect rect, {bool disabled = false}) {
    final ink = disabled
        ? bdDimDisabled(const Color(0xFF000000))
        : const Color(0xFF000000);
    final paint = _solidNoAa(ink);
    final l = rect.left.roundToDouble();
    final t = rect.top.roundToDouble();
    final r = rect.right.roundToDouble();
    final b = rect.bottom.roundToDouble();
    void px(double x, double y) =>
        canvas.drawRect(Rect.fromLTRB(x, y, x + 1, y + 1), paint);
    void hline(double x0, double x1, double y) =>
        canvas.drawRect(Rect.fromLTRB(x0, y, x1 + 1, y + 1), paint);
    void vline(double x, double y0, double y1) =>
        canvas.drawRect(Rect.fromLTRB(x, y0, x + 1, y1 + 1), paint);

    const fold = _kForLoopFold;
    final backRight = r - 5, backBottom = b - 5;
    hline(l, backRight, t);
    vline(l, t, backBottom);
    vline(backRight, t, backBottom - fold);
    hline(l, backRight - fold, backBottom);
    hline(backRight - fold, backRight, backBottom - fold);
    vline(backRight - fold, backBottom - fold, backBottom);
    for (var i = 1; i < fold; i++) {
      px(backRight - i, backBottom - fold + i);
    }
    for (final o in const [2.0, 4.0]) {
      hline(l + o, backRight + o, backBottom + o);
      vline(backRight + o, t + o, backBottom + o);
      hline(backRight + o - 2, backRight + o, t + o);
      px(l + o, backBottom + o - 1);
    }
  }

  void _drawStructureHatchBorder(
    Canvas canvas,
    Rect rect,
    int absLeft,
    int absTop, {
    bool disabled = false,
    bool error = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    final paint = _solidNoAa(dim(const Color(0xFF000000)));
    final l = rect.left.round(), t = rect.top.round();
    final w = rect.width.round(), h = rect.height.round();
    if (w < 2 || h < 2) return;
    canvas.drawRect(
      Rect.fromLTWH(l.toDouble(), t.toDouble(), w.toDouble(), 1),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTWH(l.toDouble(), (t + h - 1).toDouble(), w.toDouble(), 1),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTWH(l.toDouble(), t.toDouble(), 1, h.toDouble()),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTWH((l + w - 1).toDouble(), t.toDouble(), 1, h.toDouble()),
      paint,
    );
    final tile = error ? kBdErrorHatch : kBdStructureHatch;
    final offset = error ? style.errorHatchOffset : style.hatchOffset;
    final band = <double>[];
    final field = error ? <double>[] : null;
    void cell(int i, int j) {
      final d = math.min(math.min(i, j), math.min(w - 1 - i, h - 1 - j));
      if (d < 1 || d > kBdHatchBand) return;
      if (tile[(absTop + j + offset.y) & 3][(absLeft + i + offset.x) & 3] ==
          '#') {
        band
          ..add(l + i + 0.5)
          ..add(t + j + 0.5);
      } else {
        field
          ?..add(l + i + 0.5)
          ..add(t + j + 0.5);
      }
    }

    final sideTop = math.min(kBdHatchBand + 1, h);
    final sideBottom = math.max(h - 1 - kBdHatchBand, sideTop);
    for (var j = 0; j < sideTop; j++) {
      for (var i = 0; i < w; i++) {
        cell(i, j);
      }
    }
    for (var j = sideBottom; j < h; j++) {
      for (var i = 0; i < w; i++) {
        cell(i, j);
      }
    }
    for (var j = sideTop; j < sideBottom; j++) {
      for (var i = 0; i < math.min(kBdHatchBand + 1, w); i++) {
        cell(i, j);
      }
      for (
        var i = math.max(w - 1 - kBdHatchBand, kBdHatchBand + 1);
        i < w;
        i++
      ) {
        cell(i, j);
      }
    }
    if (field != null) {
      _drawCellPoints(canvas, field, dim(style.errorCaseGreen));
    }
    _drawCellPoints(
      canvas,
      band,
      error ? dim(style.whileBandGray) : dim(const Color(0xFF000000)),
    );
  }

  static const _kCaseInsensitiveGlyph = [
    '.####.............',
    '##..##............',
    '##..##.......###..',
    '######.####....##.',
    '##..##.......####.',
    '##..##.####.##.##.',
    '##..##.......#####',
  ];

  void _drawCaseInsensitiveBadge(
    Canvas canvas,
    Rect rect, {
    required bool disabled,
    required int oid,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : _dimFor(oid, c);
    canvas.drawRect(
      Rect.fromLTWH(rect.left + 1, rect.bottom - 10, 21, 9),
      _solidNoAa(dim(Colors.white)),
    );
    final ink = _solidNoAa(dim(const Color(0xFFFF00FF)));
    for (var r = 0; r < _kCaseInsensitiveGlyph.length; r++) {
      final mask = _kCaseInsensitiveGlyph[r];
      for (var c = 0; c < mask.length; c++) {
        if (mask.codeUnitAt(c) != 0x23) continue;
        canvas.drawRect(
          Rect.fromLTWH(rect.left + 2 + c, rect.bottom - 9 + r, 1, 1),
          ink,
        );
      }
    }
  }

  static const _kForLoopFold = 8.0;

  static const _loopBlue = Color(0xFF0033CC);

  static const _bmpIteration = 1;
  static const _bmpCount = 2;
  static const _bmpLeftShiftRegister = 3;
  static const _bmpRightShiftRegister = 4;
  static const _bmpCaseSelector = 5;
  static const _bmpConditional = 192;

  static const _forLoopNGlyph = (
    origin: (4, 3),
    rows: [
      '#.....#',
      '##....#',
      '###...#',
      '####..#',
      '#.###.#',
      '#..####',
      '#...###',
      '#....##',
      '#.....#',
    ],
  );
  static const _forLoopIGlyph = (
    origin: (7, 4),
    rows: ['##', '..', '##', '##', '##', '##', '##', '##', '##'],
  );

  static const _stopTerminal = [
    'GGGGGGGGGGGGGGGG',
    'GccccccccccccccG',
    'GccccXXXXXXccccG',
    'GcccXccccccXcccG',
    'GccXccRRRRccXccG',
    'GcXccRRRRRRccXcG',
    'GcXcRRRRRRRRcXcG',
    'GcXcRRRRRRRRcXcG',
    'GcXcRRRRRRRRcXcG',
    'GcXcRRRRRRRRcXcG',
    'GcXccRRRRRRccXcG',
    'GccXccRRRRccXccG',
    'GcccXccccccXcccG',
    'GccccXXXXXXccccG',
    'GccccccccccccccG',
    'GGGGGGGGGGGGGGGG',
  ];

  void _drawConditionalTerminal(
    Canvas canvas,
    Rect box, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    final inks = {
      'G': _solidNoAa(dim(style.booleanGreen)),
      'c': _solidNoAa(dim(kBdTerminalFill)),
      'X': _solidNoAa(dim(const Color(0xFF000000))),
      'R': _solidNoAa(dim(const Color(0xFFFF0000))),
    };
    for (final e in inks.entries) {
      _stampBitmap(
        canvas,
        e.value,
        _stopTerminal,
        box.left,
        box.top,
        on: e.key,
      );
    }
  }

  void _drawTerminalArt(
    Canvas canvas,
    Rect box,
    BdTerminalArt art,
    Color base, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    canvas.drawRect(box, _solidNoAa(dim(Colors.white)));
    final inks = {
      'B': _solidNoAa(dim(base)),
      'M': _solidNoAa(dim(bdTerminalMid(base))),
      'L': _solidNoAa(dim(bdTerminalLight(base))),
      'X': _solidNoAa(dim(const Color(0xFF000000))),
    };
    for (final e in inks.entries) {
      _stampBitmap(canvas, e.value, art.rows, box.left, box.top, on: e.key);
    }
  }

  static const _boolFalseBlock = [
    '################',
    '################',
    '##............##',
    '##............##',
    '##....#####...##',
    '##....##......##',
    '##....####....##',
    '##....##......##',
    '##....##......##',
    '##....##......##',
    '##............##',
    '##............##',
    '################',
    '################',
  ];
  static const _boolTrueBlock = [
    '################',
    '################',
    '##............##',
    '##.##########.##',
    '##.##......##.##',
    '##.####..####.##',
    '##.####..####.##',
    '##.####..####.##',
    '##.####..####.##',
    '##.####..####.##',
    '##.##########.##',
    '##............##',
    '################',
    '################',
  ];

  void _drawBoolConstant(
    Canvas canvas,
    Rect box,
    bool value, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    canvas.drawRect(box, _solidNoAa(dim(Colors.white)));
    _stampBitmap(
      canvas,
      _solidNoAa(dim(style.booleanGreen)),
      value ? _boolTrueBlock : _boolFalseBlock,
      box.left,
      box.top,
    );
  }

  void _drawLoopGlyphTerminal(
    Canvas canvas,
    Rect box,
    ({(int, int) origin, List<String> rows}) glyph, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    final ink = _solidNoAa(dim(const Color(0xFF0000FF)));
    final l = box.left.roundToDouble(), t = box.top.roundToDouble();
    canvas.drawRect(box, _solidNoAa(dim(kBdTerminalFill)));
    canvas.drawRect(Rect.fromLTWH(l, t, 16, 2), ink);
    canvas.drawRect(Rect.fromLTWH(l, t + 14, 16, 2), ink);
    canvas.drawRect(Rect.fromLTWH(l, t, 2, 16), ink);
    canvas.drawRect(Rect.fromLTWH(l + 14, t, 2, 16), ink);
    final (ox, oy) = glyph.origin;
    _stampBitmap(canvas, ink, glyph.rows, l + ox, t + oy);
  }

  void _drawGlyphText(Canvas canvas, Rect box, String glyph, Color color) {
    final run = _layoutText(
      glyph,
      color: color,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      fontStyle: FontStyle.italic,
    );
    _paintText(canvas, run, bdCenteredTextAnchor(box, run.size));
  }

  void _drawStructureTerminal(
    Canvas canvas,
    Rect box,
    int bmp, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    {
      if (box.width == 16 &&
          box.height == 16 &&
          (bmp == _bmpCount || bmp == _bmpIteration)) {
        _drawLoopGlyphTerminal(
          canvas,
          box,
          bmp == _bmpCount ? _forLoopNGlyph : _forLoopIGlyph,
          disabled: disabled,
        );
        return;
      }
      if (box.width == 16 && box.height == 16 && bmp == _bmpConditional) {
        _drawConditionalTerminal(canvas, box, disabled: disabled);
        return;
      }
      final border = switch (bmp) {
        _bmpConditional => dim(const Color(0xFF007F00)),
        _ => dim(_loopBlue),
      };
      canvas.drawRect(box, Paint()..color = Colors.white);
      canvas.drawRect(
        box,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      switch (bmp) {
        case _bmpIteration:
          _drawGlyphText(canvas, box, 'i', dim(_loopBlue));
        case _bmpCount:
          _drawGlyphText(canvas, box, 'N', dim(_loopBlue));
        case _bmpCaseSelector:
          _drawGlyphText(canvas, box, '?', border);
        case _bmpLeftShiftRegister || _bmpRightShiftRegister:
          final c = box.center;
          final tri = bmp == _bmpLeftShiftRegister
              ? (Path()
                  ..moveTo(c.dx - 4, c.dy - 3)
                  ..lineTo(c.dx + 4, c.dy - 3)
                  ..lineTo(c.dx, c.dy + 4)
                  ..close())
              : (Path()
                  ..moveTo(c.dx - 4, c.dy + 3)
                  ..lineTo(c.dx + 4, c.dy + 3)
                  ..lineTo(c.dx, c.dy - 4)
                  ..close());
          canvas.drawPath(
            tri,
            Paint()..color = dim(Colors.black).withValues(alpha: 0.87),
          );
        case _bmpConditional:
          final c = box.center;
          const r = 5.0;
          final path = Path();
          for (var k = 0; k < 8; k++) {
            final a = (k * 45 + 22.5) * math.pi / 180;
            final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
            if (k == 0) {
              path.moveTo(p.dx, p.dy);
            } else {
              path.lineTo(p.dx, p.dy);
            }
          }
          path.close();
          canvas.drawPath(path, Paint()..color = dim(const Color(0xFFCC0000)));
      }
    }
  }

  static const _selectorLeftPager = [
    '.....#',
    '...###',
    '.#####',
    '######',
    '.#####',
    '...###',
    '.....#',
  ];
  static const _selectorRightPager = [
    '#.....',
    '###...',
    '#####.',
    '######',
    '#####.',
    '###...',
    '#.....',
  ];
  static const _selectorDropdown = ['#######', '.#####.', '..###..', '...#...'];

  void _drawSmallClusterBox(Canvas canvas, SceneObject object, Rect rect) {
    final tint = _dimFor(object.oid, switch (object.members) {
      final members when members.isNotEmpty => clusterTint(
        members,
        errorCluster: object.errorCluster,
      ),
      _ => TypeKind.of(object).tint,
    });
    canvas.drawRect(rect, _solidNoAa(tint));
    canvas.drawRect(rect.deflate(1), _solidNoAa(Colors.white));
    canvas.drawRect(rect.deflate(2), _solidNoAa(tint));
    canvas.drawRect(rect.deflate(3), _solidNoAa(Colors.white));
    if (scene.table.parentOf(object)?.cls != LwObjectClass.constant) {
      return;
    }
    const glyphRows = [
      '#####.###.###',
      '#...#.#.#....',
      '#####.#.#.###',
      '......#.#.#.#',
      '.###..###.###',
    ];
    final ink = _solidNoAa(tint);
    for (var r = 0; r < glyphRows.length; r++) {
      for (var c = 0; c < glyphRows[r].length; c++) {
        if (glyphRows[r].codeUnitAt(c) != 0x23) continue;
        canvas.drawRect(
          Rect.fromLTWH(rect.left + 5 + c, rect.top + 6 + r, 1, 1),
          ink,
        );
      }
    }
  }

  void _drawCaseSelector(Canvas canvas, Rect rect) {
    final ink = _solidNoAa(Colors.black);
    final l = rect.left.roundToDouble(), t = rect.top.roundToDouble();
    final r = rect.right.roundToDouble();
    final bottom = t + 16;
    final left = l - 8, right = r + 18;
    void hline(double x0, double x1, double y) =>
        canvas.drawRect(Rect.fromLTRB(x0, y, x1 + 1, y + 1), ink);
    void vline(double x, double y0, double y1) =>
        canvas.drawRect(Rect.fromLTRB(x, y0, x + 1, y1 + 1), ink);
    canvas.drawRect(
      Rect.fromLTRB(left, t, right + 1, bottom + 1),
      _solidNoAa(Colors.white),
    );
    hline(left, right, t);
    hline(left, right, bottom);
    vline(left, t, bottom);
    vline(l, t, bottom);
    vline(r + 10, t, bottom);
    vline(right, t, bottom);
    _stampBitmap(canvas, ink, _selectorLeftPager, l - 7, t + 5);
    _stampBitmap(canvas, ink, _selectorDropdown, r + 1, t + 6);
    _stampBitmap(canvas, ink, _selectorRightPager, r + 11, t + 5);
  }

  void _drawAlignmentGrid(Canvas canvas, Size size, int spacing) {
    final line = _solidNoAa(kBdGridLine);
    final left = (origin.dx / spacing).ceil() * spacing - origin.dx;
    final top = (origin.dy / spacing).ceil() * spacing - origin.dy;
    for (var x = left; x < size.width; x += spacing) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), line);
    }
    for (var y = top; y < size.height; y += spacing) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), line);
    }
    final axis = _solidNoAa(kBdGridAxis);
    canvas
      ..drawRect(Rect.fromLTWH(-origin.dx, 0, 1, size.height), axis)
      ..drawRect(Rect.fromLTWH(0, -origin.dy, size.width, 1), axis);
  }

  void _drawDotGrid(Canvas canvas, Size size) {
    const stepPx = 12.0;
    const maxDots = 20000;
    final cells = (size.width / stepPx) * (size.height / stepPx);
    final step = cells > maxDots ? stepPx * (cells / maxDots) : stepPx;
    final dot = Paint()..color = kBdGridDot;
    for (var x = 0.0; x < size.width; x += step) {
      for (var y = 0.0; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 0.5, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant BdDiagramPainter old) =>
      !identical(old.scene, scene) ||
      !identical(old.subViIcons, subViIcons) ||
      !identical(old.xnodeFacades, xnodeFacades) ||
      !identical(old.primIcons, primIcons) ||
      !identical(old.primIconsGray, primIconsGray) ||
      !identical(old.style, style) ||
      old.iconFilterQuality != iconFilterQuality ||
      old.canvasScale != canvasScale ||
      old.drawDotGrid != drawDotGrid ||
      old.gridSpacing != gridSpacing ||
      old.origin != origin;
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.origin,
    required this.selected,
    required this.members,
    this.scene,
    this.canvasScale = 1,
  });

  final Offset origin;
  final SceneObject? selected;
  final Set<SceneObject> members;
  final DiagramScene? scene;

  final double canvasScale;

  Rect _rectOf(SceneObject o) {
    final rect = o.rect.shift(-origin);
    final key = sceneIconId(o, scene: scene);
    final art = key == null ? null : primIcons[key];
    return art == null
        ? rect
        : primIconStampRect(rect, art.width, art.height, key: key);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(canvasScale);
    if (members.isNotEmpty) {
      final mp = Paint()
        ..color = const Color(0xFFEF6C00)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      for (final member in members) {
        canvas.drawRect(_rectOf(member).inflate(1.5), mp);
      }
    }
    final sel = selected;
    if (sel != null) {
      canvas.drawRect(
        _rectOf(sel).inflate(2.5),
        Paint()
          ..color = const Color(0xFF1565C0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.origin != origin ||
      !identical(old.scene, scene) ||
      !identical(old.selected, selected) ||
      old.members.length != members.length ||
      !old.members.containsAll(members) ||
      old.canvasScale != canvasScale;
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({
    required this.object,
    required this.table,
    required this.onClose,
    this.members = const {},
  });
  final SceneObject object;
  final VoidCallback onClose;
  final DiagramScene table;

  final Set<SceneObject> members;

  static String _contentLabel(SceneObject o) {
    final label = o.text.trim();
    return label.isNotEmpty ? label : diagramClassName(o.classCode);
  }

  String get _shownFrame {
    final structure = object.structure;
    if (structure == null || structure.shown == null) return '';
    return ' · shows frame ${structure.shown! + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final bounds = object.bounds;
    final className = diagramClassName(object.classCode);
    final items = [
      for (final c in table.childrenOf(object))
        if (c.cls == LwObjectClass.itemList) ...?c.model.part?.bufValue,
    ];
    final tips = [
      for (final c in table.childrenOf(object)) ...?c.model.tipStrip?.tipTexts,
    ];
    final kind = TypeKind.of(object);
    final label = object.text.trim();
    return HeapDetailsCard(
      swatch: _objectColor(object),
      title: label.isNotEmpty ? label : className,
      subtitle:
          '$className · class 0x${object.classCode.toRadixString(16)} · oid ${object.oid}'
          '${object.labelHidden ? ' · hidden' : ''}'
          '$_shownFrame'
          '${_iconStatusSuffix(object, table)}'
          '${kind.known ? ' · type ${kind.name}' : ''}'
          '${bounds != null ? ' · ${bounds.width.toInt()}×${bounds.height.toInt()} @(${bounds.left.toInt()},${bounds.top.toInt()})' : ''}'
          '${object.parentOid != null ? ' · parent ${object.parentOid}' : ''}',
      details: [
        if (_primDetail(object, table) case final prim?)
          detailLine('primitive', prim),
        if (items.isNotEmpty)
          detailLine(
            'values',
            items.take(8).join(', ') + (items.length > 8 ? ', …' : ''),
          ),
        for (final (k, text) in tips.indexed)
          if (stripHelpMarkup(text).isNotEmpty)
            detailLine(k == 0 ? 'help' : 'tip', stripHelpMarkup(text)),
        if (object.constant?.string case final text? when text.isNotEmpty)
          detailLine('const', text),
        if (members.isNotEmpty)
          detailLine(
            'contains',
            members.map(_contentLabel).take(10).join(', ') +
                (members.length > 10 ? ', …' : ''),
          ),
      ],
      onClose: onClose,
    );
  }
}

class _BdOutline extends StatelessWidget {
  const _BdOutline({required this.outline, this.linkedSubVis = const []});
  final SceneOutline outline;

  final List<String> linkedSubVis;

  @override
  Widget build(BuildContext context) {
    final structs = outline.structuresByClass.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final labeledNodes = outline.labeledNodes;
    if (structs.isEmpty && labeledNodes.isEmpty && linkedSubVis.isEmpty) {
      return const SizedBox.shrink();
    }

    const muted = TextStyle(fontSize: 12, color: Colors.grey);
    Widget capped(String prefix, List<String> items) => Text(
      '$prefix: ' +
          items.take(20).join(', ') +
          (items.length > 20 ? ', … (+${items.length - 20})' : ''),
      style: muted,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (structs.isNotEmpty)
            Wrap(
              spacing: 10,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Control flow:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                for (final entry in structs)
                  Text('${entry.key} ×${entry.value}', style: muted),
              ],
            ),
          if (linkedSubVis.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: capped(
                'Linked subVIs (${linkedSubVis.length})',
                linkedSubVis,
              ),
            ),
          if (labeledNodes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: capped(
                'Diagram-labeled nodes (${labeledNodes.length})',
                labeledNodes,
              ),
            ),
        ],
      ),
    );
  }
}

class _ViImageStrip extends StatelessWidget {
  const _ViImageStrip(this.images);
  final ViImages images;

  @override
  Widget build(BuildContext context) {
    final icon = images.bestIcon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          if (icon != null)
            _tile(
              'VI icon (${icon.depth.value}-bit)',
              CustomPaint(
                size: const Size(36, 36),
                painter: LegacyIconPainter(icon),
              ),
              tooltip:
                  "This VI's own 32×32 icon — what a caller's subVI node shows "
                  'for it.',
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                "The VI's own icon — what a caller's subVI node shows for it."
                '${images.pngs.isEmpty ? '' : ' ${images.pngs.length} more recovered image(s) in the Images tab.'}',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(String caption, Widget child, {String? tooltip}) {
    final tile = Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              border: Border.all(color: const Color(0xFFBDBDBD)),
              borderRadius: BorderRadius.circular(3),
            ),
            child: child,
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: const TextStyle(fontSize: 9, color: Colors.grey),
          ),
        ],
      ),
    );
    return tooltip == null ? tile : Tooltip(message: tooltip, child: tile);
  }
}

/// The attachment arrow's shaft width, and how far short of the tip the shaft ends.
const double kAttachmentArrowShaftWidth = 2;

const double kAttachmentArrowShaftEnd = 11;

/// The attachment arrow's head: its length from tip to barbs, half its width across the
/// barbs, and how far the notch between the barbs cuts back toward the tip.
const double kAttachmentArrowHeadLength = 11.75;

const double kAttachmentArrowHeadHalfWidth = 3.75;

const double kAttachmentArrowHeadNotch = 3;
