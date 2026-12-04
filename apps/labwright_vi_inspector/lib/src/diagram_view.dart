import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show
        LwCarriesBasis,
        LwClassRole,
        LwDrawFlags,
        LwDrawPart,
        LwJunction,
        LwLabelFlags,
        LwObjectTextKind,
        LwRouteFidelity,
        LwTypeCodes;
import 'package:material_ui/material_ui.dart';
import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart'
    hide ViImages, EmbeddedPng, macIconArgb;

import 'bd_text_font.dart';
import 'diagram_scene.dart';
import 'wire_render.dart';
import 'generated/prim_icon_art.dart';
import 'heap_view_chrome.dart';
import 'terminal_bitmaps.dart';

import 'prim_icon_catalog.dart';
import 'prim_icon_border.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';
import 'vi_images.dart';

class ViDiagramView extends StatefulWidget {
  const ViDiagramView({
    super.key,
    required this.diagrams,
    this.table,
    this.loading,
    this.emptyHint = 'No decodable layout in this file.',
    this.subViNames = const [],
    this.viImages = const ViImages(),
    this.subViIcons = const {},
    this.sections = const [],
  });

  final List<BdDiagram>? diagrams;

  final DiagramScene? table;

  final Future<DiagramScene>? loading;

  bool get waiting => table == null && loading != null;

  final String emptyHint;

  final List<String> subViNames;

  final ViImages viImages;

  /// The icons of the diagram's sub-VIs by file name, as [resolveSubViIcons] reads them.
  final Map<String, ViIcon> subViIcons;

  final List<DecodedSection> sections;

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

  BdObject? _selected;
  Set<BdObject> _members = const {};
  Size? _lastViewport;
  Rect? _lastContent;
  bool _fitted = false;

  bool _shelfOpen = true;

  late final BdDiagram? _diagram = switch (widget.diagrams) {
    null => null,
    final diagrams => largestHeap(diagrams),
  };
  late final HeapObjectsByOid<BdObject> _byId =
      _diagram?.byId ?? HeapObjectsByOid<BdObject>(const []);

  late final Map<int, ViIcon> _subViIcons = {
    if (_diagram case final diagram?)
      for (final object in diagram.objects)
        if (kSubViCallNodeCodes.contains(object.kind))
          if (widget.subViIcons[object.label?.trim()] case final icon?)
            object.oid: icon,
  };
  Map<int, ui.Image> _xnodeFacades = const {};

  late final BdScene? _scene = switch (_diagram) {
    null => null,
    final diagram => BdScene(diagram, table: widget.table),
  };
  List<SceneObject> get _drawable => _scene?.drawable ?? const [];
  List<BdObject> get _legacyDrawable => _scene?.legacyDrawable ?? const [];
  Rect get _content => _scene?.content ?? Rect.zero;
  late final Map<LwClassRole, int> _counts = countBy(_drawable, (o) => o.role);

  late final _outline = computeBdOutline(_legacyDrawable);

  @override
  void initState() {
    super.initState();
    if (!widget.waiting && _diagram != null && widget.sections.isNotEmpty) {
      xnodeFacadesFromSections(widget.sections, _diagram).then((facades) {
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
    if (!widget.waiting) _scene?.dispose();
    for (final image in _xnodeFacades.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.waiting) {
      return FutureBuilder(
        future: widget.loading,
        builder: (context, loaded) => switch (loaded.data) {
          null => heapPlaceholder('Reading the block diagram…'),
          final table => ViDiagramView(
            diagrams: widget.diagrams,
            table: table,
            emptyHint: widget.emptyHint,
            subViNames: widget.subViNames,
            viImages: widget.viImages,
            subViIcons: widget.subViIcons,
            sections: widget.sections,
          ),
        },
      );
    }
    if (_diagram == null) return heapPlaceholder(widget.emptyHint);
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
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _diagramStack(content, _scene!.ordered)),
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
                          primIconsGrey: primIconsGrey,
                          iconFilterQuality: FilterQuality.low,
                          canvasScale: _anchorScale,
                        ),
                        foregroundPainter: _OverlayPainter(
                          origin: content.topLeft,
                          selected: _selected,
                          members: _members,
                          diagram: _diagram,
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
              diagram: _diagram,
              table: _scene?.table,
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
    BdObject? hit;
    var bestArea = double.infinity;
    for (final drawn in objects) {
      final object = _scene!.legacy(drawn);
      final bounds = drawn.rect;
      var left = bounds.left, top = bounds.top;
      var right = bounds.right, bottom = bounds.bottom;
      final key = loadedPrimIconIdOf(object, diagram: _scene.diagram);
      final art = key == null ? null : primIcons[key];
      if (art != null) {
        final stamp = primIconStampRect(
          Rect.fromLTRB(left, top, right, bottom),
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
        if (!primIconHit(object, x, y, diagram: _scene.diagram)) continue;
        final area = bounds.width * bounds.height;
        if (area <= bestArea) {
          bestArea = area;
          hit = object;
        }
      }
    }
    setState(() {
      _selected = hit;
      _members = hit != null && hit.category == BdObjectKind.structure
          ? nodesWithin(hit, _legacyDrawable)
          : membersOf(hit, _byId);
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

Color _typeColor(ViTypeKind kind) => switch (kind) {
  ViTypeKind.numericFloat => const Color(0xFFE8732A),
  ViTypeKind.numericInt => const Color(0xFF1F6FE0),
  ViTypeKind.enumRing => const Color(0xFF1FA0C0),
  ViTypeKind.string => const Color(0xFFDD00DD),
  ViTypeKind.boolean => const Color(0xFF2A8A2A),
  ViTypeKind.cluster => const Color(0xFF8A6B3A),
  ViTypeKind.array => const Color(0xFF4A6BB0),
  ViTypeKind.refnum => const Color(0xFF3A8A8A),
  ViTypeKind.path => const Color(0xFF3FA64B),
  ViTypeKind.clnNode => const Color(0xFFE8C547),
  ViTypeKind.unknown => const Color(0xFF707070),
};

Color _kindColor(LwClassRole role) => switch (role) {
  LwClassRole.node => const Color(0xFFE8C547),
  LwClassRole.terminal => const Color(0xFF5C9BD6),
  LwClassRole.terminalCluster => const Color(0xFF2BB8A8),
  LwClassRole.structure => const Color(0xFF9A6B2E),
  LwClassRole.frame => const Color(0xFF9A6B2E),
  LwClassRole.decoration => const Color(0xFFBDBDBD),
  LwClassRole.wire => const Color(0xFF303030),
  _ => const Color(0xFF9E9E9E),
};

Color _objectColor(SceneObject object) =>
    object.role == LwClassRole.terminal &&
        sceneTypeKind(object) != ViTypeKind.unknown
    ? _typeColor(sceneTypeKind(object))
    : _kindColor(object.role);

ViTypeKind sceneTypeKind(SceneObject object) {
  if (object.carriesBasis == LwCarriesBasis.unknown) return ViTypeKind.unknown;
  return switch (object.carries) {
    LwTypeCodes.i8 ||
    LwTypeCodes.i16 ||
    LwTypeCodes.i32 ||
    LwTypeCodes.i64 ||
    LwTypeCodes.u8 ||
    LwTypeCodes.u16 ||
    LwTypeCodes.u32 ||
    LwTypeCodes.u64 => ViTypeKind.numericInt,
    LwTypeCodes.sgl ||
    LwTypeCodes.dbl ||
    LwTypeCodes.ext ||
    LwTypeCodes.complexSgl ||
    LwTypeCodes.complexDbl ||
    LwTypeCodes.complexExt => ViTypeKind.numericFloat,
    LwTypeCodes.enumU8 ||
    LwTypeCodes.enumU16 ||
    LwTypeCodes.enumU32 => ViTypeKind.enumRing,
    LwTypeCodes.boolean => ViTypeKind.boolean,
    LwTypeCodes.string ||
    LwTypeCodes.cString ||
    LwTypeCodes.pascalString ||
    LwTypeCodes.subString => ViTypeKind.string,
    LwTypeCodes.path => ViTypeKind.path,
    LwTypeCodes.cluster => ViTypeKind.cluster,
    LwTypeCodes.array ||
    LwTypeCodes.subArray ||
    LwTypeCodes.arrayDataPointer => ViTypeKind.array,
    LwTypeCodes.refnum => ViTypeKind.refnum,
    LwTypeCodes.function when object.carriesBasis == LwCarriesBasis.evidence =>
      ViTypeKind.clnNode,
    _ => ViTypeKind.unknown,
  };
}

Color labviewTypeColor(ViTypeKind kind) => switch (kind) {
  ViTypeKind.numericFloat => const Color(0xFFFF6600),
  ViTypeKind.numericInt => const Color(0xFF0000FF),
  ViTypeKind.enumRing => const Color(0xFF0000FF),
  ViTypeKind.string => const Color(0xFFFF00FF),
  ViTypeKind.boolean => const Color(0xFF006600),
  ViTypeKind.path => const Color(0xFF006666),
  ViTypeKind.clnNode => const Color(0xFFE8C547),
  ViTypeKind.cluster ||
  ViTypeKind.array ||
  ViTypeKind.refnum => const Color(0xFF8A8A8A),
  ViTypeKind.unknown => const Color(0xFF8A8A8A),
};

const Color kBdCanvas = Color(0xFFFFFFFF);

const Color kBdGridDot = Color(0x0C000000);

const Color kBdSubViNodeFill = Color(0xFFECECEC);

const Color kBdPrimitiveNodeFill = Color(0xFFFBEEC2);

const Color kBdUnknownTerminalFill = Color(0xFFD8D8D8);

const Color kBdWireColor = Color(0xFF2B2B2B);

const Color kBdTunnelBorder = Color(0xFF444444);

const Color kBdTerminalFill = Color(0xFFFFFFCC);

ViDataType? _dataTypeOfTypeKind(ViTypeKind kind) => switch (kind) {
  ViTypeKind.boolean => ViDataType.boolean,
  ViTypeKind.string => ViDataType.string,
  ViTypeKind.cluster => ViDataType.cluster,
  ViTypeKind.path => ViDataType.path,
  ViTypeKind.enumRing => ViDataType.enumU8,
  _ => null,
};

Color _clusterTint(List<ViType> members) => isErrorClusterShape(members)
    ? const Color(0xFF666600)
    : members.any((m) => !m.kind.isNumeric)
    ? const Color(0xFFFF00FF)
    : labviewTypeColor(ViTypeKind.cluster);

Color bdTerminalTypeColor(BdObject object) {
  final resolved = object.resolvedType;
  if (object.typeKind == ViTypeKind.array && resolved != null) {
    if (resolved.elementType case final element?) {
      if (element.kind == ViDataType.cluster &&
          resolved.elementMembers.isNotEmpty) {
        return _clusterTint(resolved.elementMembers);
      }
      return labviewTypeColor(
        typeKindOfDataType(element.kind) ?? ViTypeKind.unknown,
      );
    }
  }
  if (object.typeKind == ViTypeKind.cluster &&
      resolved != null &&
      resolved.members.isNotEmpty) {
    return _clusterTint(resolved.members);
  }
  return labviewTypeColor(object.typeKind);
}

const int kDefaultStructureRgb = 0x7F7F7F;

typedef GlobalHatchOffset = ({int x, int y});

const GlobalHatchOffset kNoHatchOffset = (x: 0, y: 0);

const kBdStructureHatch = ['.#.#', '#.#.', '##..', '..##'];

const kBdHatchBand = 5;

const kBdErrorHatch = ['#...', '...#', '..#.', '.#..'];

class BdRenderStyle {
  const BdRenderStyle({
    this.whileBandGrey = const Color(0xFF777777),
    this.errorCaseGreen = const Color(0xFF99FF99),
    this.booleanGreen = const Color(0xFF006600),
    this.hatchOffset = kNoHatchOffset,
    this.errorHatchOffset = kNoHatchOffset,
    this.wireCycleOffset = kNoHatchOffset,
  });

  final Color whileBandGrey;

  final Color errorCaseGreen;

  final Color booleanGreen;

  final GlobalHatchOffset hatchOffset;

  final GlobalHatchOffset errorHatchOffset;

  final GlobalHatchOffset wireCycleOffset;
}

const Color kBdDisabledChromeGrey = Color(0xFFAAAAAA);

Color? bdDecodedColor(int? rgb) =>
    rgb == null ? null : Color(0xFF000000 | (rgb & 0xFFFFFF));

int bdLabelBackingRgb(int rgb) => rgb == 0xFFFFD7 ? 0xFFFFCC : rgb;

Color? bdFillColor(BdObject object) =>
    bdDecodedColor(object.contentRgb) ?? bdDecodedColor(object.bgRgb);

Color bdDimDisabled(Color color) =>
    Color(0xFF000000 | dimDisabledFrameRgb(color.toARGB32() & 0xFFFFFF));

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
  WireStyle.solid1px || WireStyle.dotted => (0, 0),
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

int bdRouteClosingSign(ViWireRoute route, WireRouteDirection direction) =>
    route.jointSigns.isEmpty
    ? direction.dx + direction.dy
    : route.jointSigns.last;

Color bdWireColor(
  ViWire wire,
  Map<int, Color> typedTerminalColors, {
  Map<int, Color> sourceOutputColors = const {},
}) {
  for (final anchor in wire.endpointAnchors) {
    if (anchor == null) continue;
    final color =
        typedTerminalColors[_packRect(
          anchor.top,
          anchor.left,
          anchor.bottom,
          anchor.right,
        )];
    if (color != null) return color;
  }
  final source = wire.endpointAnchors.firstWhere(
    (anchor) => anchor != null,
    orElse: () => null,
  );
  if (source != null) {
    final color =
        sourceOutputColors[_packRect(
          source.top,
          source.left,
          source.bottom,
          source.right,
        )];
    if (color != null) return color;
  }
  final wordKind = wire.elementTypeKind;
  if (wordKind != null && wordKind != ViTypeKind.unknown) {
    return labviewTypeColor(wordKind);
  }
  return kBdWireColor;
}

const Map<String, (int, int, List<String>)> kBdRadixMarkerGlyphs = {
  'x': (1, 5, ['#..#', '.##.', '.##.', '#..#']),
  'X': (1, 5, ['#..#', '.##.', '.##.', '#..#']),
  'b': (1, 3, ['#...', '#...', '###.', '#..#', '#..#', '###.']),
  'B': (1, 3, ['#...', '#...', '###.', '#..#', '#..#', '###.']),
};

int _packRect(int top, int left, int bottom, int right) =>
    ((top + 0x8000) << 48) |
    ((left + 0x8000) << 32) |
    ((bottom + 0x8000) << 16) |
    (right + 0x8000);

String? _primDetail(BdObject object, BdDiagram? diagram) {
  final key =
      loadedPrimIconIdOf(object, diagram: diagram) ?? primIconArtKeyOf(object);
  if (key == null) return null;
  final name = primIconName(key);
  final status = kPrimIconStatus[name];
  final iconPart =
      'icon $name${status == null ? ' (no asset)' : ' ${status.name}'}';
  if (object.primitive?.primResId case final primResId?) {
    final op = PrimOp.fromId(primResId);
    final opPart = op == null
        ? 'primResID $primResId (uncatalogued — numeric id only)'
        : 'primResID $primResId = ${op.opName} (${op.basis == PrimNameBasis.corpusLabel ? 'corpus-labelled' : 'adjacency-inferred'})';
    return '$opPart · $iconPart';
  }
  return 'class 0x${object.kind.toRadixString(16)} single-op identity '
      '(no primResID record — nodes of this class share one operation; a '
      'visible difference between two of them is undecoded state) · $iconPart';
}

String _iconStatusSuffix(BdObject object, BdDiagram? diagram) {
  final key =
      loadedPrimIconIdOf(object, diagram: diagram) ?? primIconArtKeyOf(object);
  if (key == null) return '';
  final name = primIconName(key);
  final status = kPrimIconStatus[name];
  return status == null ? '' : ' · icon ${status.name}';
}

PrimIconArt? primIconArtFor(
  BdObject object,
  BdDiagram diagram,
  Map<int, PrimIconArt> icons,
) {
  final base = primIconArtKeyOf(object);
  if (base == null) return null;
  final key = resolvePrimIconKey(base, diagram.version)!;
  if (isPrimitiveIconKey(base)) return icons[key];
  final variant =
      icons[resolvePrimIconKey(
        bdClassVariantIconKey(diagram, object),
        diagram.version,
      )!];
  if (variant != null) {
    final b = object.absBounds;
    if (b != null && variant.width == b.width && variant.height == b.height) {
      return variant;
    }
  }
  final legacy = icons[key];
  final b = object.absBounds;
  if (legacy == null || b == null) return legacy;
  return legacy.width == b.width && legacy.height == b.height ? legacy : null;
}

/// Whether [key] names a primitive's art (a `primResID` or one of its option variants) rather
/// than a single-op class's, whose art varies with the node's size.
bool isPrimitiveIconKey(int key) => key >= 0 || primIconOptionOf(key) != null;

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

/// The disabled-structure variants of [primIcons], greyed through [_greyDisabledColor].
final Map<int, PrimIconArt> primIconsGrey = {};

/// The LabVIEW generations of each icon key that has several: the first major each one
/// serves and its own key, in ascending order.
final Map<int, List<(int, int)>> primIconVersions = {};

/// The key of the art [key] shows in a VI saved by LabVIEW [version]: the generation that
/// starts at or before the VI's major, else the oldest; [key] itself when it has one.
int? resolvePrimIconKey(int? key, String? version) {
  final generations = key == null ? null : primIconVersions[key];
  if (generations == null) return key;
  final major = int.tryParse((version ?? '').split('.').first) ?? 0;
  var chosen = generations.first.$2;
  for (final (from, id) in generations) {
    if (from <= major) chosen = id;
  }
  return chosen;
}

/// Raises every icon in [kPrimIconArt] into [primIcons] and [primIconsGrey]; the app calls it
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
  final greyPalette = Int32List.fromList([
    0,
    for (final argb in palette.skip(1)) _greyDisabledColor(argb),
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
    final greyPixels = Uint8List(width * height * 4);
    final alpha = Uint8List(width * height);
    for (var i = 0; i < indices.length; i++) {
      final index = indices[i];
      if (index == 0) continue;
      final argb = palette[index], grey = greyPalette[index] & 0xff;
      pixels[i * 4] = (argb >> 16) & 0xff;
      pixels[i * 4 + 1] = (argb >> 8) & 0xff;
      pixels[i * 4 + 2] = argb & 0xff;
      pixels[i * 4 + 3] = 0xff;
      greyPixels[i * 4] = greyPixels[i * 4 + 1] = greyPixels[i * 4 + 2] = grey;
      greyPixels[i * 4 + 3] = 0xff;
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
    final greyImage = _imageOf(rects, greyPalette, width, height);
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
    primIconsGrey[id] = PrimIconArt(
      width: width,
      height: height,
      rgba: greyPixels,
      alpha: alpha,
      cornerAa: corners,
      inkBounds: inkBounds,
      image: greyImage,
      sharp: _prescaled(greyImage),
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

/// The disabled-structure grey of one opaque ARGB colour: white for light colours, 170 otherwise.
int _greyDisabledColor(int argb) {
  final r = (argb >> 16) & 0xff, g = (argb >> 8) & 0xff, b = argb & 0xff;
  final v = r + g + b >= 3 * 204 ? 255 : 170;
  return 0xff000000 | (v << 16) | (v << 8) | v;
}

Future<ui.Image> decodeImage(Uint8List bytes) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromList(bytes, completer.complete);
  return completer.future;
}

Future<Map<int, ui.Image>> xnodeFacadesFromSections(
  List<DecodedSection> sections,
  BdDiagram diagram,
) async {
  final xnodes = [
    for (final o in diagram.objects)
      if (o.objectClass == BdObjectClass.xnode && o.absBounds != null) o,
  ];
  if (xnodes.isEmpty) return const {};
  final dsims = [
    for (final s in sections)
      if (s.tag == 'DSIM') s,
  ];
  final out = <int, ui.Image>{};
  for (var k = 0; k < xnodes.length && k < dsims.length; k++) {
    final payload = dsims[k].bytes;
    if (payload.length < 46) continue;
    final image = ViDataSpaceImage(payload);
    if (image is! ViDataSpacePng) continue;
    final png = image.png;
    final b = xnodes[k].absBounds!;
    if (png.width != b.right - b.left || png.height != b.bottom - b.top) {
      continue;
    }
    final codec = await ui.instantiateImageCodec(png.serialize());
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData();
    frame.image.dispose();
    if (data == null) continue;
    final px = Uint8List.fromList(data.buffer.asUint8List());
    for (var i = 0; i < px.length; i += 4) {
      final magenta = px[i] == 255 && px[i + 1] == 0 && px[i + 2] == 255;
      px[i + 3] = magenta ? 0 : 255 - px[i + 3];
    }
    out[xnodes[k].oid] = await imageFromRgba(px, png.width, png.height);
  }
  return out;
}

Future<Map<int, ui.Image>> loadXnodeFacades(
  Uint8List viBytes,
  BdDiagram diagram,
) async {
  if (!diagram.objects.any(
    (o) => o.objectClass == BdObjectClass.xnode && o.absBounds != null,
  )) {
    return const {};
  }
  List<DecodedSection> sections;
  try {
    sections = decodeSections(viBytes);
  } catch (_) {
    return const {};
  }
  return xnodeFacadesFromSections(sections, diagram);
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

ui.Rect? primIconInkBounds(int key) => primIcons[key]?.inkBounds;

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

int? loadedPrimIconIdOf(BdObject object, {BdDiagram? diagram}) {
  final version = diagram?.version;
  final base = primIconArtKeyOf(object);
  if (base == null) return null;
  final key = resolvePrimIconKey(base, version)!;
  if (isPrimitiveIconKey(base)) return key;
  final b = object.absBounds;
  if (b == null) return key;
  if (diagram != null) {
    final id = resolvePrimIconKey(
      bdClassVariantIconKey(diagram, object),
      version,
    )!;
    final art = primIcons[id];
    if (art != null && art.width == b.width && art.height == b.height) {
      return id;
    }
  }
  for (var t = 0; t <= 15; t++) {
    final id = resolvePrimIconKey(
      classVariantIconKey(object.kind, t),
      version,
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

bool primIconHit(BdObject object, double x, double y, {BdDiagram? diagram}) {
  final id = loadedPrimIconIdOf(object, diagram: diagram);
  final art = id == null ? null : primIcons[id];
  final bounds = object.absBounds;
  if (art == null || bounds == null) return true;
  final stamp = primIconStampRect(
    Rect.fromLTRB(
      bounds.left.toDouble(),
      bounds.top.toDouble(),
      bounds.right.toDouble(),
      bounds.bottom.toDouble(),
    ),
    art.width,
    art.height,
    key: id,
  );
  final ix = (x - stamp.left).floor();
  final iy = (y - stamp.top).floor();
  if (ix < 0 || iy < 0 || ix >= art.width || iy >= art.height) return false;
  return art.alpha[iy * art.width + ix] > 0;
}

int? primIconInkEdge(
  BdObject object, {
  required bool horizontal,
  required int cross,
  required int sign,
  BdDiagram? diagram,
}) {
  final id = loadedPrimIconIdOf(object, diagram: diagram);
  final art = id == null ? null : primIcons[id];
  final b = object.absBounds;
  if (art == null || b == null) return null;
  final stamp = primIconStampRect(
    Rect.fromLTRB(
      b.left.toDouble(),
      b.top.toDouble(),
      b.right.toDouble(),
      b.bottom.toDouble(),
    ),
    art.width,
    art.height,
    key: id,
  );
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

const int _closingStep = 1;

typedef _BdWireSeg = ({
  bool horizontal,
  int lo,
  int hi,
  int bandLo,
  int bandHi,
});

class BdScene {
  BdScene(
    BdDiagram diagram, {
    DiagramScene? table,
    List<ViWire>? wires,
    List<BdObject>? drawable,
  }) : semantics = ViDiagramSemantics(
         diagram,
         wires: wires,
         drawable: drawable,
       ),
       _wireOids = wires == null ? null : {for (final w in wires) w.signalOid},
       _drawableOids = drawable == null
           ? null
           : {for (final o in drawable) o.oid} {
    this.table = table ?? _legacyScene(semantics);
  }

  final Set<int>? _wireOids;

  final Set<int>? _drawableOids;

  final ViDiagramSemantics semantics;

  late final DiagramScene table;

  SceneLabel? labelOf(int oid) => table.byOid[oid]?.label;

  bool labelHidden(int oid) => labelOf(oid)?.hidden ?? false;

  bool labelNoBacking(int oid) => labelOf(oid)?.noBacking ?? false;

  bool labelBold(int oid) => labelOf(oid)?.bold ?? false;

  bool labelCentred(int oid) => labelOf(oid)?.centred ?? false;

  int labelInset(int oid) => labelOf(oid)?.inset ?? scenePlainLabelInset;

  int? labelCellHeight(int oid) => labelOf(oid)?.cellHeight;

  BdObject legacy(SceneObject o) => semantics.diagram.byId[o.oid]!;

  late final List<SceneMark> paint = [
    for (final item in table.paint)
      if (table.wireOf.containsKey(item.object.oid) &&
              item.object.role == LwClassRole.wire
          ? _wireOids?.contains(item.object.oid) ?? true
          : _drawableOids == null ||
                item.flags.has(LwDrawFlags.wireTerminal) ||
                item.flags.has(LwDrawFlags.glyph) ||
                item.flags.has(LwDrawFlags.shellWrap) ||
                _drawableOids.contains(item.object.oid))
        if (item.flags.has(LwDrawFlags.glyph) ||
            item.flags.has(LwDrawFlags.wireTerminal) ||
            item.flags.has(LwDrawFlags.shellWrap) ||
            table.wireOf.containsKey(item.object.oid) ||
            semantics.diagram.byId[item.object.oid]?.absBounds != null)
          item,
  ];

  late final List<SceneObject> ordered = [
    for (final item in table.drawn)
      if (semantics.diagram.byId[item.oid] case final o?
          when o.absBounds != null)
        item,
  ];

  BdDiagram get diagram => semantics.diagram;

  List<SceneObject> get drawable => ordered;

  late final List<BdObject> legacyDrawable = [
    for (final o in ordered) legacy(o),
  ];

  List<ViWire> get wires => semantics.wires;

  late final Set<int> disabledOids = {
    for (final o in table.drawn)
      if (o.disabled) o.oid,
  };

  late final Set<int> errorCaseOids = {
    for (final o in table.drawn)
      if (o.errorCase) o.oid,
  };

  Map<HeapRect, BdBorderTerminal> get borderTerminalKinds =>
      semantics.borderTerminalKinds;

  Map<int, List<({HeapRect box, int bmp})>> get structureTerminals =>
      semantics.structureTerminals;

  Map<int, String> get constValues => semantics.constValues;

  List<HeapRect> get furnitureBounds => semantics.furnitureBounds;

  late final Rect content = sceneContentRect(
    drawable.where((o) => o.role != LwClassRole.wire),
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

DiagramScene _legacyScene(ViDiagramSemantics semantics) {
  final diagram = semantics.diagram;
  final indexOf = <int, int>{};
  for (var i = 0; i < diagram.objects.length; i++) {
    indexOf.putIfAbsent(diagram.objects[i].oid, () => i);
  }
  final drawnOids = {for (final o in semantics.ordered) o.oid};
  final disabled = semantics.disabledOids;
  final errorCases = semantics.errorCaseOids;
  Rect? rectOf(HeapRect? b) => b == null
      ? null
      : Rect.fromLTRB(
          b.left.toDouble(),
          b.top.toDouble(),
          b.right.toDouble(),
          b.bottom.toDouble(),
        );
  final objects = <SceneObject>[
    for (var i = 0; i < diagram.objects.length; i++)
      _legacySceneObject(
        diagram.objects[i],
        i,
        indexOf,
        drawnOids.contains(diagram.objects[i].oid)
            ? rectOf(diagram.objects[i].absBounds)
            : null,
        LwDrawFlags(
          (disabled.contains(diagram.objects[i].oid)
                  ? LwDrawFlags.disabled.bits
                  : 0) |
              (errorCases.contains(diagram.objects[i].oid)
                  ? LwDrawFlags.errorCase.bits
                  : 0),
        ),
        rectOf(diagram.objects[i].absBounds),
      ),
  ];
  return DiagramScene.assemble(
    objects: objects,
    drawn: [for (final o in semantics.ordered) objects[indexOf[o.oid]!]],
  );
}

SceneObject _legacySceneObject(
  BdObject o,
  int index,
  Map<int, int> indexOf,
  Rect? drawRect,
  LwDrawFlags flags,
  Rect? bounds,
) {
  final (carries, basis) = switch (o.typeKind) {
    ViTypeKind.numericInt => (LwTypeCodes.i32, LwCarriesBasis.type),
    ViTypeKind.numericFloat => (LwTypeCodes.dbl, LwCarriesBasis.type),
    ViTypeKind.enumRing => (LwTypeCodes.enumU16, LwCarriesBasis.type),
    ViTypeKind.path => (LwTypeCodes.path, LwCarriesBasis.type),
    ViTypeKind.clnNode => (LwTypeCodes.function, LwCarriesBasis.evidence),
    ViTypeKind.string => (LwTypeCodes.string, LwCarriesBasis.type),
    ViTypeKind.boolean => (LwTypeCodes.boolean, LwCarriesBasis.type),
    ViTypeKind.cluster => (LwTypeCodes.cluster, LwCarriesBasis.type),
    ViTypeKind.array => (LwTypeCodes.array, LwCarriesBasis.type),
    ViTypeKind.refnum => (LwTypeCodes.refnum, LwCarriesBasis.type),
    ViTypeKind.unknown => (LwTypeCodes.voidType, LwCarriesBasis.unknown),
  };
  final role = switch (o.category) {
    BdObjectKind.structure => LwClassRole.structure,
    BdObjectKind.frame => LwClassRole.frame,
    BdObjectKind.node => LwClassRole.node,
    BdObjectKind.terminal => LwClassRole.terminal,
    BdObjectKind.terminalCluster => LwClassRole.terminalCluster,
    BdObjectKind.wire => LwClassRole.wire,
    BdObjectKind.decoration => LwClassRole.decoration,
    BdObjectKind.unknown => LwClassRole.unknown,
  };
  var labelFlags = 0;
  if (o.isLabelHidden) labelFlags |= LwLabelFlags.hidden.bits;
  if (o.labelJustifyCenter) labelFlags |= LwLabelFlags.centred.bits;
  if (o.labelTextInset != scenePlainLabelInset) {
    labelFlags |= LwLabelFlags.inset.bits;
  }
  if (o.hasFlag(ViObjFlag.labelNoBacking)) {
    labelFlags |= LwLabelFlags.noBacking.bits;
  }
  if (o.labelIsBold) labelFlags |= LwLabelFlags.bold.bits;
  return SceneObject(
    index: index,
    oid: o.oid,
    parent: indexOf[o.parentOid],
    parentOid: o.parentOid,
    end: index + 1,
    classCode: o.kind,
    role: role,
    bounds: bounds,
    objFlags: 0,
    background: o.bgRgb,
    foreground: o.fgRgb,
    content: o.contentRgb,
    chrome: o.structRgb,
    carries: carries,
    carriesBasis: basis,
    text: o.label ?? '',
    shortText: 0,
    label: SceneLabel(
      flags: LwLabelFlags(labelFlags),
      cellHeight: o.labelFont?.resolvedSize,
    ),
    drawRect: drawRect,
    flags: flags,
  );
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

Offset bdCentredTextAnchor(Rect box, Size text) => Offset(
  box.left + ((box.width - text.width) / 2).floorToDouble(),
  box.top + ((box.height - text.height) / 2).floorToDouble(),
);

double bdCentredTextTop(Rect box, double textHeight) =>
    box.top + ((box.height - textHeight) / 2).floorToDouble();

double bdCentredLabelLeft(Rect bounds, double textWidth) =>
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
    this.primIconsGrey = const {},
    this.iconFilterQuality = FilterQuality.none,
    this.canvasScale = 1,
    this.drawDotGrid = true,
    this.style = const BdRenderStyle(),
  });

  final BdScene scene;

  BdGlyph _glyph(
    String glyph,
    Color color,
    double fontSize,
    FontWeight fontWeight,
    FontStyle? fontStyle,
  ) {
    final key = (
      glyph,
      color.toARGB32(),
      fontSize,
      fontWeight,
      fontStyle,
      bdTextFontFamily,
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
          fontFamily: bdTextFontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final main = build(color);
    final hinted = fontSize == kBdTextSize && glyph.length == 1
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
    int? maxLines,
  }) {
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
      bdTextFontFamily,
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
  List<ViWire> get wires => scene.wires;
  Set<int> get disabledOids => scene.disabledOids;
  Set<int> get errorCaseOids => scene.errorCaseOids;
  Map<HeapRect, BdBorderTerminal> get borderTerminalKinds =>
      scene.borderTerminalKinds;
  Map<int, List<({HeapRect box, int bmp})>> get structureTerminals =>
      scene.structureTerminals;
  Map<int, String> get constValues => scene.constValues;

  final Map<int, ViIcon> subViIcons;

  final Map<int, ui.Image> xnodeFacades;

  final Map<int, PrimIconArt> primIcons;

  final Map<int, PrimIconArt> primIconsGrey;

  final BdRenderStyle style;

  Rect _toCanvas(HeapRect rect) => Rect.fromLTRB(
    rect.left - origin.dx,
    rect.top - origin.dy,
    rect.right - origin.dx,
    rect.bottom - origin.dy,
  );

  Color _dimFor(int oid, Color color) => disabledOids.contains(oid)
      ? bdDimDisabled(color).withValues(alpha: color.a)
      : color;

  final FilterQuality iconFilterQuality;

  final double canvasScale;

  final bool drawDotGrid;

  Rect _rectOf(SceneObject object) => object.rect.shift(-origin);

  @override
  void paint(Canvas canvas, Size size) {
    scene.paintedText.clear();
    canvas.scale(canvasScale);
    size = Size(size.width / canvasScale, size.height / canvasScale);
    canvas.drawRect(Offset.zero & size, Paint()..color = kBdCanvas);
    if (drawDotGrid) _drawDotGrid(canvas, size);

    final arrayShellOids = {
      for (final o in objects)
        if (scene.legacy(o).objectClass == BdObjectClass.numeric &&
            o.parentOid != null)
          o.parentOid!,
    };
    final drawnSegments = <_BdWireSeg>[];
    final terminalColors = <Rect, (Color, bool)>{};
    final stampedPrimIcons = <({Rect dst, int id})>[];
    for (final item in scene.paint) {
      final object = item.object;
      final flags = item.flags;
      switch (item.part) {
        case LwDrawPart.backing:
          _paintLabelBacking(canvas, object);
          continue;
        case LwDrawPart.text:
          _paintCaption(canvas, object);
          continue;
        case LwDrawPart.arrow:
          _paintAttachmentArrow(canvas, object);
          continue;
        case LwDrawPart.strip:
          _drawCaseSelector(canvas, _rectOf(object));
          continue;
        case LwDrawPart.whole:
      }
      if (flags.has(LwDrawFlags.shellWrap)) continue;
      if (flags.has(LwDrawFlags.glyph)) {
        _paintGlyph(canvas, item);
        continue;
      }
      if (flags.has(LwDrawFlags.wireTerminal)) {
        _paintWireTerminal(canvas, item, terminalColors);
        continue;
      }
      final wire = scene.table.wireOf[object.oid];
      if (wire != null && object.role == LwClassRole.wire) {
        _drawSceneWire(canvas, wire, object, drawnSegments, terminalColors);
        _paintWireObject(canvas, object);
        continue;
      }
      switch (object.role) {
        case LwClassRole.decoration:
          _paintDecoration(canvas, object);
        case LwClassRole.wire:
          _paintWireObject(canvas, object);
        case LwClassRole.structure:
          _paintStructure(canvas, object, arrayShellOids: arrayShellOids);
        default:
          _paintSolid(canvas, object, stampedPrimIcons);
      }
    }
  }

  bool _isBackdrop(SceneObject deco) {
    final bounds = deco.rect;
    for (final other in objects) {
      if (other.role != LwClassRole.node &&
          other.role != LwClassRole.structure &&
          other.role != LwClassRole.terminal) {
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
    if (scene.legacy(object).objectClass == BdObjectClass.attachmentArrow) {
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

  static bool _drawsGlyphs(BdObjectClass objectClass) => switch (objectClass) {
    BdObjectClass.forLoop ||
    BdObjectClass.whileLoop ||
    BdObjectClass.caseStructure ||
    BdObjectClass.flatSequence ||
    BdObjectClass.sequenceFrame ||
    BdObjectClass.disableStructure => true,
    _ => false,
  };

  void _paintGlyph(Canvas canvas, SceneMark item) {
    var owner = scene.table.parentOf(item.object);
    while (owner != null && owner.role != LwClassRole.structure) {
      owner = scene.table.parentOf(owner);
    }
    if (owner == null) return;
    final legacyOwner = scene.legacy(owner);
    if (!_drawsGlyphs(legacyOwner.objectClass)) return;
    if (legacyOwner.objectClass == BdObjectClass.cluster) return;
    final bmp = scene.legacy(item.object).termBmp;
    if (bmp == null) return;
    final r = item.rect;
    _drawStructureTerminals(
      canvas,
      Rect.fromLTWH(-origin.dx, -origin.dy, 0, 0),
      [
        (
          box: HeapRect(
            top: r.top.toInt(),
            left: r.left.toInt(),
            bottom: r.bottom.toInt(),
            right: r.right.toInt(),
          ),
          bmp: bmp,
        ),
      ],
      disabled: item.flags.has(LwDrawFlags.disabled),
    );
  }

  void _paintWireTerminal(
    Canvas canvas,
    SceneMark item,
    Map<Rect, (Color, bool)> terminalColors,
  ) {
    final rect = item.rect.shift(-origin);
    final colored = terminalColors[rect];
    if (colored == null) return;
    final (color, wireDisabled) = colored;
    final disabled = item.flags.has(LwDrawFlags.disabled);
    _drawBorderTerminalChrome(canvas, rect, (
      objectClass: scene.legacy(item.object).objectClass,
      hollow: item.flags.has(LwDrawFlags.hollow),
      centreDot: item.flags.has(LwDrawFlags.centreDot),
      disabled: disabled,
    ), disabled && !wireDisabled ? bdDimDisabled(color) : color);
  }

  void _paintStructure(
    Canvas canvas,
    SceneObject object, {
    required Set<int> arrayShellOids,
  }) {
    {
      final legacy = scene.legacy(object);
      if (legacy.objectClass == BdObjectClass.cluster) {
        final rect = _rectOf(object);
        if (rect.width <= 40 && rect.height <= 24) {
          _drawSmallClusterBox(canvas, legacy, rect);
          return;
        }
      }
      final rect = _rectOf(object);
      final structDisabled = disabledOids.contains(object.oid);
      final structColor = switch (object.chrome == kDefaultStructureRgb
          ? null
          : bdDecodedColor(object.chrome)) {
        null => null,
        final c => _dimFor(object.oid, c),
      };
      if (legacy.objectClass == BdObjectClass.array &&
          arrayShellOids.contains(object.oid)) {
        _drawArrayConstantShell(canvas, legacy);
        return;
      }
      switch (legacy.objectClass) {
        case BdObjectClass.forLoop:
          _drawForLoopBorder(canvas, rect, disabled: structDisabled);
        case BdObjectClass.whileLoop:
          _drawWhileLoopBand(
            canvas,
            rect,
            structColor,
            disabled: structDisabled,
          );
        case BdObjectClass.caseStructure:
          _drawStructureHatchBorder(
            canvas,
            rect,
            legacy.absBounds!.left,
            legacy.absBounds!.top,
            disabled: structDisabled,
            error: errorCaseOids.contains(object.oid),
          );
          if (legacy.hasFlag(ViObjFlag.caseInsensitiveSelector)) {
            _drawCaseInsensitiveBadge(
              canvas,
              rect,
              disabled: structDisabled,
              oid: object.oid,
            );
          }
        case BdObjectClass.flatSequence:
          _drawFlatSequenceBorder(canvas, rect, legacy);
        case BdObjectClass.sequenceFrame:
          break;
        case BdObjectClass.disableStructure:
          final showsDisabled = scene.diagram
              .childrenOf(legacy)
              .any(
                (k) =>
                    k.objectClass == BdObjectClass.caseSelectorLabel &&
                    k.label?.trim().toLowerCase() == 'disabled',
              );
          if (showsDisabled) {
            final grey = _solidNoAa(
              _dimFor(object.oid, const Color(0xFF999999)),
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, rect.width, 1),
              grey,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 1),
              grey,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.left, rect.top, 1, rect.height),
              grey,
            );
            canvas.drawRect(
              Rect.fromLTWH(rect.right - 1, rect.top, 1, rect.height),
              grey,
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
              _dimFor(object.oid, _kindColor(LwClassRole.structure));
          if (structColor != null) {
            canvas.drawRect(
              rect,
              Paint()..color = structColor.withValues(alpha: 0.12),
            );
          }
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

  void _paintWireObject(Canvas canvas, SceneObject object) {
    final rect = _rectOf(object);
    if (rect.width == 0 && rect.height == 0) return;
    canvas.drawLine(
      rect.topLeft,
      rect.bottomRight,
      Paint()
        ..color = _kindColor(LwClassRole.wire)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.square,
    );
  }

  void _paintLabelBacking(Canvas canvas, SceneObject object) {
    final rect = _rectOf(object);
    final backing = bdDecodedColor(bdLabelBackingRgb(object.background!));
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
  ) {
    final rect = _rectOf(object);
    final legacy = scene.legacy(object);
    if (legacy.objectClass == BdObjectClass.cluster &&
        rect.width <= 40 &&
        rect.height <= 24) {
      _drawSmallClusterBox(canvas, legacy, rect);
      return;
    }
    switch (object.role) {
      case LwClassRole.terminal:
        _paintTerminal(canvas, object, rect);
      case LwClassRole.node:
        _paintNode(canvas, object, rect, stampedPrimIcons);
      default:
        _paintPlainSolid(canvas, object, rect);
    }
  }

  void _paintTerminal(Canvas canvas, SceneObject object, Rect rect) {
    final legacy = scene.legacy(object);
    final isIndicator = legacy.panelTerminal?.isIndicator;
    var box = rect;
    if (constValues[object.oid] != null) {
      final kids = scene.diagram.childrenOf(legacy);
      final named = kids.any(
        (c) =>
            c.objectClass == BdObjectClass.textLabel &&
            !scene.labelHidden(c.oid) &&
            (c.label?.trim().isNotEmpty ?? false),
      );
      if (named) {
        for (final c in kids) {
          final b = c.absBounds;
          if (c.objectClass == BdObjectClass.chrome &&
              b != null &&
              b.right > b.left) {
            box = _toCanvas(b);
            break;
          }
        }
      }
    }
    final constHolder = scene.diagram.byId[object.parentOid ?? -1];
    final boolValue = constHolder?.constant?.boolValue;
    if (boolValue != null && box.width == 16 && box.height == 14) {
      _drawBoolConstant(
        canvas,
        box,
        boolValue,
        disabled: disabledOids.contains(object.oid),
      );
      return;
    }
    final kind = sceneTypeKind(object);
    final artType = legacy.dataType ?? _dataTypeOfTypeKind(kind);
    if (artType != null &&
        isIndicator != null &&
        box.width == 32 &&
        box.height == 16) {
      final elementKind = artType == ViDataType.array
          ? legacy.resolvedType?.elementType?.kind
          : null;
      final art = elementKind != null
          ? bdArrayTerminalArtFor(elementKind, indicator: isIndicator == true)
          : bdTerminalArtFor(artType, indicator: isIndicator == true);
      if (art != null) {
        _drawTerminalArt(
          canvas,
          box,
          art,
          disabled: disabledOids.contains(object.oid),
        );
        return;
      }
    }
    final typed = kind != ViTypeKind.unknown || object.foreground != null;
    final tint = _dimFor(
      object.oid,
      kind != ViTypeKind.unknown
          ? labviewTypeColor(kind)
          : (bdDecodedColor(object.foreground) ?? kBdUnknownTerminalFill),
    );
    final border = typed ? tint : _dimFor(object.oid, const Color(0xFF5A5A5A));
    final constValue = constValues[object.oid];
    final shellParent = scene.diagram.byId[object.parentOid ?? -1];
    if (legacy.objectClass == BdObjectClass.numeric &&
        shellParent?.objectClass == BdObjectClass.array) {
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
      if (legacy.objectClass == BdObjectClass.string && box.width > 8) {
        canvas.drawRect(
          Rect.fromLTWH(box.left, box.top, 4, box.height),
          _solidNoAa(border),
        );
      }
      if (legacy.objectClass == BdObjectClass.path &&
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
        constValue != null ||
        shellParent?.objectClass == BdObjectClass.constant;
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
          kBdRadixMarkerGlyphs[bdFormatConversion(
            bdDisplayFormatOf(scene.diagram, object.oid),
          )];
      final radixPart = marker == null
          ? null
          : scene.diagram
                .childrenOf(legacy)
                .where(
                  (part) =>
                      part.objectClass == BdObjectClass.controlPart &&
                      part.absBounds != null,
                )
                .firstOrNull;
      if (marker != null && radixPart != null) {
        final (dx, dy, rows) = marker;
        final corner = _toCanvas(radixPart.absBounds!).topLeft;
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
        Offset(box.right - 4 - run.width, bdCentredTextTop(box, run.height)),
        clip: box.deflate(hasRadixMarker ? 2 : 1),
      );
    }
    final glyph =
        constValue != null ||
            legacy.dataType == null ||
            (shellParent?.objectClass == BdObjectClass.constant &&
                bdDrawnConstText(shellParent) != null)
        ? null
        : dataTypeGlyph(legacy.dataType!);
    if (glyph != null &&
        box.width >= 6.0 * glyph.length + 10 &&
        box.height >= 13) {
      final run = _layoutText(
        glyph,
        color: border,
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
      );
      _paintText(canvas, run, bdCentredTextAnchor(box, run.size));
    }
  }

  void _paintNode(
    Canvas canvas,
    SceneObject object,
    Rect rect,
    List<({Rect dst, int id})> stampedPrimIcons,
  ) {
    final legacy = scene.legacy(object);
    final isSubVi = kSubViCallNodeCodes.contains(legacy.kind);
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
    if (legacy.objectClass == BdObjectClass.bundleByName) {
      _paintGrowableNode(canvas, legacy, rect);
      return;
    }
    final icon = subViIcons[object.oid];
    final iconKey = primIconArtKeyOf(legacy);
    final disabled = disabledOids.contains(object.oid);
    final primIcon =
        (disabled
            ? primIconArtFor(legacy, scene.diagram, primIconsGrey)
            : null) ??
        primIconArtFor(legacy, scene.diagram, primIcons);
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
          : loadedPrimIconIdOf(legacy, diagram: scene.diagram);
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
    final glyph = switch (legacy.primitive?.primResId) {
      final id? when icon == null && primIcon == null => primOpGlyph(
        PrimOp.fromId(id),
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
      _paintText(canvas, run, bdCentredTextAnchor(rect, run.size));
    }
  }

  void _paintGrowableNode(Canvas canvas, BdObject object, Rect rect) {
    canvas.drawRect(
      rect,
      Paint()..color = _dimFor(object.oid, const Color(0xFF444444)),
    );
    canvas.drawRect(
      rect.deflate(1),
      Paint()..color = _dimFor(object.oid, Colors.white),
    );
    final rows = <HeapRect>[];
    final rowTerms = <(BdObject, HeapRect)>[];
    final cells = <HeapRect>[];
    final nodeH = object.absBounds!.bottom - object.absBounds!.top;
    final nodeW = object.absBounds!.right - object.absBounds!.left;
    for (final dco in scene.diagram.childrenOf(object)) {
      if (dco.objectClass != BdObjectClass.terminalHolder) continue;
      for (final t in scene.diagram.childrenOf(dco)) {
        final tb = t.termBounds;
        if (t.objectClass != BdObjectClass.byNameTerminal || tb == null)
          continue;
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
      final elementKind = term.typeKind == ViTypeKind.array
          ? term.resolvedType?.elementType?.kind
          : null;
      final rowColor = elementKind != null
          ? labviewTypeColor(
              typeKindOfDataType(elementKind) ?? ViTypeKind.unknown,
            )
          : labviewTypeColor(term.typeKind);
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
      _paintText(canvas, run, bdCentredTextAnchor(cell, run.size), clip: cell);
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
  /// line between the two centres enters the target's drawn box, its tail the pixel where the
  /// line from that tip to the label's centre leaves the label, and the shaft runs from the
  /// tail toward the target's centre, stopping short of the tip.
  void _paintAttachmentArrow(Canvas canvas, SceneObject drawn) {
    final diagram = scene.diagram;
    {
      final label = scene.legacy(drawn);
      final glyph = diagram
          .byId[label.refsOf(HeapRefKind.attachmentRef)?.firstOrNull ?? -1];
      final target =
          diagram.byId[glyph
                  ?.refsOf(HeapRefKind.attachedObjectRef)
                  ?.firstOrNull ??
              -1];
      final lb = label.absBounds;
      if (glyph == null || target == null || lb == null) return;
      final targetRect = _attachmentTargetRect(target);
      if (targetRect == null) return;
      final labelRect = _toCanvas(lb);
      final labelCentre = _pixelOf(labelRect.center);
      final targetCentre = _pixelOf(targetRect.center);
      final tip = _rayPixelAt(labelCentre, targetCentre, (p, d) {
        return _rayEntersRect(p, d, targetRect);
      });
      if (tip == null) return;
      final tail = _rayPixelAt(tip, labelCentre, (p, d) {
        return _rayEntersRect(p, d, labelRect);
      });
      if (tail == null) return;
      final head = tip + const Offset(0.5, 0.5);
      final foot = tail + const Offset(0.5, 0.5);
      final aim = targetCentre + const Offset(0.5, 0.5) - foot;
      if (aim.distance == 0) return;
      final along = aim / aim.distance;
      final across = Offset(-along.dy, along.dx);
      final reach =
          (head - foot).dx * along.dx +
          (head - foot).dy * along.dy -
          kAttachmentArrowShaftEnd;
      final ink = Paint()
        ..color = _dimFor(label.oid, Colors.black)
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
  }

  /// The box an attachment arrow aims at: the icon art stamped for a primitive, the element
  /// frame of an array, else the object's absolute box.
  Rect? _attachmentTargetRect(BdObject target) {
    final bounds = _absRectOf(target);
    if (bounds == null) return null;
    if (target.objectClass == BdObjectClass.array) {
      final frame = _arrayElementFrame(target, bounds);
      if (frame != null) return _toCanvas(frame);
    }
    final rect = _toCanvas(bounds);
    final id = loadedPrimIconIdOf(target);
    final art = id == null ? null : primIcons[id];
    if (art == null) return rect;
    return primIconStampRect(rect, art.width, art.height, key: id);
  }

  /// The frame around an array's elements: the largest chrome child that reaches the
  /// array's bottom-right corner without starting at its top-left.
  HeapRect? _arrayElementFrame(BdObject array, HeapRect bounds) {
    HeapRect? frame;
    for (final child in scene.diagram.childrenOf(array)) {
      final b = child.bounds;
      if (child.objectClass != BdObjectClass.chrome || b == null) continue;
      if (b.right != bounds.width || b.bottom != bounds.height) continue;
      if (b.left <= 0 && b.top <= 0) continue;
      if (frame == null || b.width * b.height > frame.width * frame.height) {
        frame = b;
      }
    }
    if (frame == null) return null;
    return HeapRect(
      top: bounds.top + frame.top,
      left: bounds.left + frame.left,
      bottom: bounds.top + frame.bottom,
      right: bounds.left + frame.right,
    );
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

  /// The absolute box of [object]: its bounds, or its terminal box within the nearest bounded
  /// ancestor.
  HeapRect? _absRectOf(BdObject object) {
    final bounds = object.absBounds;
    if (bounds != null) return bounds;
    final term = object.termBounds;
    if (term == null) return null;
    var owner = scene.diagram.parentOf(object);
    while (owner != null && owner.absBounds == null) {
      owner = scene.diagram.parentOf(owner);
    }
    final ob = owner?.absBounds;
    if (ob == null) return null;
    return HeapRect(
      top: ob.top + term.top,
      left: ob.left + term.left,
      bottom: ob.top + term.bottom,
      right: ob.left + term.right,
    );
  }

  void _paintCaption(Canvas canvas, SceneObject object) {
    {
      final legacy = scene.legacy(object);
      if (kBdTextLabelClasses.contains(legacy.objectClass)) {
        if (object.labelHidden) return;
        String? text = legacy.objectClass == BdObjectClass.caseSelectorLabel
            ? (object.text.trim().isEmpty ? null : object.text)
            : object.text.trim();
        if (text == null || text.isEmpty) {
          final diagramById = scene.diagram.byId;
          String? constValue;
          var ancestorOid = object.parentOid;
          for (var hop = 0; hop < 4 && ancestorOid != null; hop++) {
            final ancestor = diagramById[ancestorOid];
            if (ancestor == null) break;
            final decoded = bdDrawnConstText(ancestor);
            if (decoded != null) {
              constValue = decoded;
              break;
            }
            ancestorOid = ancestor.parentOid;
          }
          text =
              constValue ??
              (scene.table.byOid[object.parentOid]?.drawn ?? false
                  ? scene.diagram.byId[object.parentOid ?? -1]?.typeName
                  : null);
        }
        if (text == null || text.isEmpty) return;
        final rect = _rectOf(object);
        if (rect.width < 8 || rect.height < 8) return;
        final selector = legacy.objectClass == BdObjectClass.caseSelectorLabel;
        final cellHeight = object.label?.cellHeight;
        final fontSize = cellHeight == null
            ? kBdTextSize
            : bdEmForCellHeight(cellHeight);
        final run = _layoutText(
          text,
          color: _dimFor(
            object.oid,
            bdDecodedColor(object.foreground) ?? Colors.black,
          ),
          fontSize: fontSize,
          fontWeight: scene.labelBold(object.oid)
              ? FontWeight.w700
              : FontWeight.w400,
          maxLines: math.max(1, (rect.height / bdLineBox(fontSize)).round()),
        );
        final centered = !selector && scene.labelCentred(object.oid);
        _paintText(
          canvas,
          run,
          selector
              ? Offset(rect.left + 1, bdCentredTextTop(rect, run.height))
              : centered
              ? Offset(bdCentredLabelLeft(rect, run.width), rect.top + 1)
              : rect.topLeft +
                    Offset(scene.labelInset(object.oid).toDouble(), 1),
          clip: selector
              ? Rect.fromLTRB(rect.left, rect.top, rect.right - 4, rect.bottom)
              : null,
        );
        return;
      }
      final String? text;
      if (object.role == LwClassRole.structure ||
          object.role == LwClassRole.node) {
        text = null;
      } else {
        final literal = bdDrawnConstText(legacy);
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
        rect.topLeft + Offset(scene.labelInset(object.oid).toDouble(), 1),
        clip: rect.deflate(1),
      );
    }
  }

  late final List<(Rect, BdObject)> _artNodes = [
    for (final o in objects)
      if (loadedPrimIconIdOf(scene.legacy(o), diagram: scene.diagram)
          case final id? when primIcons[id] != null)
        (_rectOf(o), scene.legacy(o)),
  ];

  static bool _reversed(List<Offset> leg) =>
      leg.first.dx > leg.last.dx || leg.first.dy > leg.last.dy;

  List<Offset>? _stubAcrossArt(SceneWire wire, List<Offset> leg) {
    final lo = leg.first, hi = leg.last;
    if (!_reversed(leg) && lo != hi) return null;
    final bool horizontal;
    if (lo.dy == hi.dy && lo.dx != hi.dx) {
      horizontal = true;
    } else if (lo.dx == hi.dx && lo.dy != hi.dy) {
      horizontal = false;
    } else {
      final a = wire.ends.first.anchor, b = wire.ends.last.anchor;
      if (a == null || b == null) return null;
      horizontal =
          (a.center.dx - b.center.dx).abs() >=
          (a.center.dy - b.center.dy).abs();
    }
    double? edge(Offset p, int sign) {
      final probe = horizontal
          ? p.translate(sign.toDouble(), 0)
          : p.translate(0, sign.toDouble());
      for (final (box, object) in _endArt(wire)) {
        final face = switch ((horizontal, sign < 0)) {
          (true, true) => box.right == p.dx,
          (true, false) => box.left == probe.dx,
          (false, true) => box.bottom == p.dy,
          (false, false) => box.top == probe.dy,
        };
        if (!face || !box.contains(probe)) continue;
        final found = primIconInkEdge(
          object,
          horizontal: horizontal,
          cross: (horizontal ? p.dy + origin.dy : p.dx + origin.dx).floor(),
          sign: sign,
          diagram: scene.diagram,
        );
        if (found == null) return null;
        return (sign < 0 ? found : found - 1) -
            (horizontal ? origin.dx : origin.dy);
      }
      return null;
    }

    final low = edge(lo, -1) ?? (horizontal ? lo.dx : lo.dy);
    final high = edge(hi, 1) ?? (horizontal ? hi.dx : hi.dy);
    return horizontal
        ? [Offset(low, lo.dy), Offset(high, hi.dy)]
        : [Offset(lo.dx, low), Offset(hi.dx, high)];
  }

  late final List<(Rect, BdObject)> _iconNodes = [
    for (final o in objects)
      if (loadedPrimIconIdOf(scene.legacy(o), diagram: scene.diagram) != null)
        (_rectOf(o), scene.legacy(o)),
  ];

  List<(Rect, BdObject)> _endArt(SceneWire wire) => [
    for (final end in wire.ends)
      if (_artBox(end.anchor) case final node?
          when _artNodes.any((a) => a.$1 == node.$1))
        node,
  ];

  (Rect, BdObject)? _artBox(Rect? anchor) {
    if (anchor == null) return null;
    final box = anchor.shift(-origin);
    for (final node in _iconNodes) {
      if (node.$1 == box) return node;
    }
    return null;
  }

  Rect? _inkRect(Rect box, BdObject object) {
    final id = loadedPrimIconIdOf(object, diagram: scene.diagram);
    final art = id == null ? null : primIcons[id];
    final ink = art?.inkBounds;
    if (art == null || ink == null) return null;
    return ink.shift(
      primIconStampRect(box, art.width, art.height, key: id).topLeft,
    );
  }

  int? _inkEdgeAt(BdObject object, bool horizontal, Offset p, int sign) =>
      primIconInkEdge(
        object,
        horizontal: horizontal,
        cross: (horizontal ? p.dy + origin.dy : p.dx + origin.dx).floor(),
        sign: sign,
        diagram: scene.diagram,
      );

  bool _meetStubArt(SceneWire wire, List<Offset> leg, int at) {
    final p = leg[at];
    final q = leg[at == 0 ? 1 : at - 1];
    final axes = [if (p.dy == q.dy) true, if (p.dx == q.dx) false];
    for (final pass in const [true, false]) {
      for (final (box, object) in _endArt(wire)) {
        for (final horizontal in axes) {
          final cross = horizontal ? p.dy : p.dx;
          if (cross < (horizontal ? box.top : box.left) ||
              cross >= (horizontal ? box.bottom : box.right)) {
            continue;
          }
          final along = horizontal ? p.dx : p.dy;
          final int d;
          if (along == (horizontal ? box.left : box.top) - 1) {
            d = 1;
          } else if (along == (horizontal ? box.right : box.bottom) + 1) {
            d = -1;
          } else {
            continue;
          }
          final travel = (horizontal ? p.dx - q.dx : p.dy - q.dy).sign.toInt();
          if (pass && at != 0 && travel != 0 && travel != d) continue;
          final edge = _inkEdgeAt(object, horizontal, p, d);
          if (edge == null) return true;
          final target = edge - d - (horizontal ? origin.dx : origin.dy);
          leg[at] = horizontal ? Offset(target, p.dy) : Offset(p.dx, target);
          return (target - (horizontal ? q.dx : q.dy)) * -d <= 0 || at == 0;
        }
      }
    }
    return true;
  }

  void _meetArt(SceneWire wire, List<List<Offset>> legs) {
    if (legs.length != 1 || legs.single.length < 2 || wire.ends.length < 2) {
      return;
    }
    final leg = legs.single;
    final stub = wire.fidelity == LwRouteFidelity.stub;
    for (final last in [false, true]) {
      final at = last ? leg.length - 1 : 0;
      final p = leg[at], q = leg[last ? at - 1 : 1];
      final horizontal = p.dy == q.dy;
      if (!horizontal && p.dx != q.dx) continue;
      final d = (horizontal ? p.dx - q.dx : p.dy - q.dy).sign.toInt();
      if (d == 0) continue;
      final along = horizontal ? p.dx : p.dy;
      if (stub && leg.length > 2) {
        if (!_meetStubArt(wire, leg, at)) {
          legs.clear();
          return;
        }
        continue;
      }
      if (stub) {
        for (final (box, object) in _endArt(wire)) {
          final cross = horizontal ? p.dy : p.dx;
          if (cross < (horizontal ? box.top : box.left) ||
              cross >= (horizontal ? box.bottom : box.right)) {
            continue;
          }
          final face = d > 0
              ? (horizontal ? box.left : box.top) - 1
              : (horizontal ? box.right : box.bottom);
          if (along != face) continue;
          final edge = _inkEdgeAt(object, horizontal, p, d);
          if (edge == null) break;
          final target =
              (d > 0 ? edge - 1 : edge) - (horizontal ? origin.dx : origin.dy);
          leg[at] = horizontal ? Offset(target, p.dy) : Offset(p.dx, target);
          break;
        }
        continue;
      }
      final node = _artBox(
        last ? wire.ends.last.anchor : wire.ends.first.anchor,
      );
      if (node == null) continue;
      final (box, object) = node;
      final centre = horizontal
          ? ((box.left + box.right + 2 * origin.dx) / 2).floorToDouble() -
                origin.dx
          : ((box.top + box.bottom + 2 * origin.dy) / 2).floorToDouble() -
                origin.dy;
      if (!last) {
        final ink = _inkRect(box, object) ?? box;
        if (along != centre) continue;
        leg[0] = horizontal
            ? Offset(ink.center.dx, p.dy)
            : Offset(p.dx, ink.center.dy);
        continue;
      }
      final lo = horizontal ? box.left : box.top;
      final hi = (horizontal ? box.right : box.bottom) - 1;
      final cross = horizontal ? p.dy : p.dx;
      if (cross < (horizontal ? box.top : box.left) ||
          cross >= (horizontal ? box.bottom : box.right)) {
        continue;
      }
      final edge = _inkEdgeAt(object, horizontal, p, d);
      final ink = _inkRect(box, object) ?? box;
      final shift = horizontal ? origin.dx : origin.dy;
      final closing =
          (along - (horizontal ? q.dx : q.dy)).abs() == _closingStep;
      final onFace = along == lo || along == hi + 1;
      if (onFace || (!closing && along > lo && along < hi)) {
        final faceEdge = onFace
            ? _inkEdgeAt(object, horizontal, p, along == lo ? 1 : -1)
            : edge;
        final target = faceEdge != null
            ? faceEdge - shift
            : horizontal
            ? ink.center.dx
            : ink.center.dy;
        leg[at] = horizontal ? Offset(target, p.dy) : Offset(p.dx, target);
      } else if (along > lo && along < hi) {
        final target = edge != null
            ? edge - shift
            : d > 0
            ? (horizontal ? ink.left : ink.top)
            : (horizontal ? ink.right : ink.bottom) - 1;
        if ((target - (horizontal ? q.dx : q.dy)) * d > 0) {
          leg[at] = horizontal ? Offset(target, p.dy) : Offset(p.dx, target);
        } else {
          leg.removeLast();
        }
      }
    }
  }

  void _drawSceneWire(
    Canvas canvas,
    SceneWire wire,
    SceneObject object,
    List<_BdWireSeg> drawn,
    Map<Rect, (Color, bool)> terminalColors,
  ) {
    final style = wireStyle(wire);
    var color = wireColor(wire) ?? kBdWireColor;
    var errorBraid = false;
    if (measuredWireStyle(wire) == WireStyle.braid) {
      errorBraid =
          wireCarriesErrorCluster(wire) ||
          wireColor(wire) == null ||
          color == kWireErrorCluster;
      if (errorBraid) color = kWireErrorCluster;
    }
    final wireDisabled = object.disabled;
    if (wireDisabled) color = bdDimDisabled(color);
    for (final end in wire.ends) {
      final anchor = end.anchor;
      final meets = end.meets;
      if (anchor == null || meets == null) continue;
      if (anchor.width <= 0 && anchor.height <= 0) continue;
      terminalColors[meets.shift(-origin)] = (color, wireDisabled);
    }
    final legs = <List<Offset>>[];
    final junctions = <Offset>{};
    for (final segment in wire.segments) {
      final from = segment.from - origin, to = segment.to - origin;
      if (legs.isEmpty || legs.last.last != from) {
        legs.add([from]);
      }
      legs.last.add(to);
      if (segment.fromJunction != LwJunction.none) junctions.add(from);
      if (segment.toJunction != LwJunction.none) junctions.add(to);
    }
    if (wire.fidelity == LwRouteFidelity.stub &&
        legs.length == 1 &&
        legs.single.length == 2) {
      final leg = legs.single;
      final across = _stubAcrossArt(wire, leg);
      if (across != null) {
        final moved = across.first != leg.first || across.last != leg.last;
        leg.setAll(0, across);
        if (moved && _reversed(leg)) legs.clear();
      }
    }
    if (wire.fidelity != LwRouteFidelity.stub) {
      legs.removeWhere((leg) => leg.every((p) => p == leg.first));
    }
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
          for (final neighbour in [
            if (segmentIndex >= 2) leg[segmentIndex - 2],
            if (segmentIndex + 1 < leg.length) leg[segmentIndex + 1],
          ]) {
            final nCross = (horizontal ? neighbour.dx : neighbour.dy).floor();
            if (nCross + bandLo < runLo) runLo = nCross + bandLo;
            if (nCross + bandHi > runHi) runHi = nCross + bandHi;
          }
        }
        if (style == WireStyle.braid && !horizontal) {
          for (final neighbour in [
            if (segmentIndex >= 2) leg[segmentIndex - 2],
            if (segmentIndex + 1 < leg.length) leg[segmentIndex + 1],
          ]) {
            final nCross = (horizontal ? neighbour.dx : neighbour.dy).floor();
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

  void _drawFlatSequenceBorder(Canvas canvas, Rect rect, BdObject seq) {
    final black = _dimFor(seq.oid, Colors.black);
    final grey = _dimFor(seq.oid, const Color(0xFFDDDDDD));
    final blackFill = _solidNoAa(black);
    final greyFill = _solidNoAa(grey);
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
      px(greyFill, l, y0 + rows[1], w);
      px(greyFill, l, y0 + rows[8], w);
      px(blackFill, l, y0 + rows[9], w);
      for (final holeRow in [rows[2], rows[7]]) {
        px(greyFill, l, y0 + holeRow, w);
      }
      for (final sideRow in [rows[3], rows[4], rows[5], rows[6]]) {
        px(greyFill, l, y0 + sideRow, w);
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
      px(greyFill, l + 2, t + 1, 3, b - t - 2);
      px(blackFill, l + 5, innerTop, 1, sideH);
      px(blackFill, r - 6, innerTop, 1, sideH);
      px(greyFill, r - 5, t + 1, 3, b - t - 2);
      for (var y = t + 1; y < b - 1; y++) {
        final greyFirst = (((y + origin.dy).round() + 1) ~/ 2).isOdd;
        px(greyFirst ? greyFill : blackFill, l, y.toDouble());
        px(greyFirst ? blackFill : greyFill, l + 1, y.toDouble());
        px(greyFirst ? blackFill : greyFill, r - 2, y.toDouble());
        px(greyFirst ? greyFill : blackFill, r - 1, y.toDouble());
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
      final frames = scene.diagram
          .childrenOf(seq)
          .where(
            (c) =>
                c.objectClass == BdObjectClass.sequenceFrame &&
                c.absBounds != null,
          )
          .toList();
      for (var i = 0; i + 1 < frames.length; i++) {
        cum += frames[i].absBounds!.right - frames[i].absBounds!.left;
        px(blackFill, l + cum - 6, innerTop, 1, sideH);
        px(greyFill, l + cum - 5, innerTop - 1, 5, sideH + 2);
        px(blackFill, l + cum, innerTop, 1, sideH);
      }
    }
  }

  void _drawArrayConstantShell(Canvas canvas, BdObject shell) {
    final children = scene.diagram.childrenOf(shell).toList();
    ViTypeKind elementType = ViTypeKind.unknown;
    BdObject? element;
    for (final c in children) {
      if (c.objectClass != BdObjectClass.numeric) continue;
      if (c.typeKind != ViTypeKind.unknown) elementType = c.typeKind;
      if (c.absBounds != null &&
          (element == null || c.absBounds!.right > element.absBounds!.right)) {
        element = c;
      }
    }
    final tint = _dimFor(shell.oid, labviewTypeColor(elementType));
    final fill = _solidNoAa(tint);
    void border(HeapRect b) {
      final l = (b.left - origin.dx).toDouble();
      final t = (b.top - origin.dy).toDouble();
      final w = (b.right - b.left).toDouble();
      final h = (b.bottom - b.top).toDouble();
      if (w <= 0 || h <= 0) return;
      canvas.drawRect(Rect.fromLTWH(l, t, w, 1), fill);
      canvas.drawRect(Rect.fromLTWH(l, t + h - 1, w, 1), fill);
      canvas.drawRect(Rect.fromLTWH(l, t, 1, h), fill);
      canvas.drawRect(Rect.fromLTWH(l + w - 1, t, 1, h), fill);
    }

    bool contains(HeapRect outer, HeapRect inner) =>
        outer.left <= inner.left &&
        outer.top <= inner.top &&
        outer.right >= inner.right &&
        outer.bottom >= inner.bottom;
    final white = _solidNoAa(Colors.white);
    for (final b in bdArrayShellWrapRects(scene.diagram, shell.oid)) {
      canvas.drawRect(
        Rect.fromLTWH(
          (b.left - origin.dx).toDouble(),
          (b.top - origin.dy).toDouble(),
          (b.right - b.left).toDouble(),
          (b.bottom - b.top).toDouble(),
        ),
        white,
      );
      border(b);
    }
    for (final c in children) {
      final b = c.absBounds;
      if (c.objectClass == BdObjectClass.numeric &&
          b != null &&
          !identical(c, element)) {
        for (final part in scene.diagram.childrenOf(c)) {
          final pb = part.absBounds;
          if (pb == null) continue;
          if (part.objectClass == BdObjectClass.controlPart ||
              part.objectClass == BdObjectClass.chrome)
            border(pb);
          if (part.objectClass == BdObjectClass.chrome &&
              pb.width >= 10 &&
              pb.height >= 12) {
            final indexText = '${shell.arrayIndex ?? 0}';
            final run = _layoutText(
              indexText,
              color: _dimFor(shell.oid, Colors.black),
              maxLines: 1,
            );
            _paintText(
              canvas,
              run,
              Offset(
                (pb.left + 2 - origin.dx).toDouble(),
                bdCentredTextTop(_toCanvas(pb), run.height),
              ),
            );
          }
          if (part.objectClass == BdObjectClass.controlPart) {
            final up = pb.top == b.top;
            final cx = (pb.left + 3 - origin.dx).toDouble();
            for (var i = 0; i < 4; i++) {
              final half = [0, 1, 1, 2][i];
              final row = up ? pb.top + 2 + i : pb.bottom - 4 - i;
              canvas.drawRect(
                Rect.fromLTWH(
                  cx - half,
                  (row - origin.dy).toDouble(),
                  2.0 * half + 1,
                  1,
                ),
                fill,
              );
            }
          }
        }
      }
    }
    if (element == null) return;
    final cell = element.absBounds!;
    final cellW = cell.width, cellH = cell.height;
    if (cellW <= 0 || cellH <= 0) return;
    HeapRect grid = cell;
    var gridArea = 1 << 60;
    for (final c in children) {
      final b = c.absBounds;
      if (c.objectClass != BdObjectClass.chrome ||
          b == null ||
          !contains(b, cell))
        continue;
      final area = b.width * b.height;
      if (area < gridArea) {
        grid = b;
        gridArea = area;
      }
    }
    final cols = math.max(1, grid.width ~/ cellW);
    final rows = math.max(1, grid.height ~/ cellH);
    final holder = scene.diagram.byId[shell.parentOid ?? -1];
    final values = holder?.constant?.array;
    final dims = holder?.constant?.arrayDims;
    final format = bdDisplayFormatOf(scene.diagram, element.oid);
    final marker = kBdRadixMarkerGlyphs[bdFormatConversion(format)];
    var radixDx = 2, radixDy = 3;
    for (final part in scene.diagram.childrenOf(element)) {
      if (part.objectClass == BdObjectClass.controlPart &&
          part.absBounds != null) {
        radixDx = part.absBounds!.left - cell.left;
        radixDy = part.absBounds!.top - cell.top;
      }
    }
    final windowStart = dims != null && dims.length >= 2
        ? 0
        : (shell.arrayIndex ?? 0);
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
            (grid.left + i * cellW - origin.dx).toDouble(),
            (grid.top + j * cellH - origin.dy).toDouble(),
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
        ? bdFormatConstValue(value, format)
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
        bdCentredTextTop(cell, run.height),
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
        final olive = _solidNoAa(const Color(0xFF666600));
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
        final olive = _solidNoAa(const Color(0xFF666600));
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

  static void _drawCellPoints(
    Canvas canvas,
    List<double> centres,
    Color color,
  ) {
    if (centres.isEmpty) return;
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.fromList(centres),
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
    BdBorderTerminal info,
    Color wireColor,
  ) {
    final objectClass = info.objectClass;
    final ringColor = info.disabled ? kBdDisabledChromeGrey : kBdTunnelBorder;
    final creamColor = info.disabled
        ? bdDimDisabled(kBdTerminalFill)
        : kBdTerminalFill;
    final noAa = _solidNoAa(wireColor);
    if (kBdTunnelClasses.contains(objectClass)) {
      {
        if (info.hollow) {
          canvas.drawRect(t, _solidNoAa(creamColor));
          if (t.width == 9 && t.height == 9) {
            const ring = ['xx.xx', 'x...x', 'x...x', 'x...x', 'xx.xx'];
            _stampBitmap(canvas, noAa, ring, t.left + 2, t.top + 2, on: 'x');
          }
        } else {
          canvas.drawRect(t, noAa);
          if (info.centreDot && t.width >= 7 && t.height >= 7) {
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
    } else if (kBdShiftRegisterClasses.contains(objectClass)) {
      {
        canvas.drawRect(t, noAa);
        canvas.drawRect(t.deflate(2), _solidNoAa(creamColor));
        if (t.width == 16 && t.height == 12) {
          final down = objectClass == BdObjectClass.leftShiftRegister;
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
    } else if (objectClass == BdObjectClass.caseSelectorTerminal) {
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
    final grey = tint ?? dim(style.whileBandGrey);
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
      bool grey1;
      if (dt < band && dl < band) {
        grey1 = _kWhileCornerTL[dt][dl] == '#';
      } else if (dt < band && dr < band) {
        grey1 = _kWhileCornerTR[dt][dr] == '#';
      } else if (db < band && dl < band) {
        grey1 = _kWhileCornerBL[db][dl] == '#';
      } else {
        grey1 = true;
      }
      if (grey1) add(x, y);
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
    _drawCellPoints(canvas, pts, grey);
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
      error ? dim(style.whileBandGrey) : dim(const Color(0xFF000000)),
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
    BdTerminalArt art, {
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    canvas.drawRect(box, _solidNoAa(dim(Colors.white)));
    final inks = {
      'B': _solidNoAa(dim(art.base)),
      'M': _solidNoAa(dim(art.mid)),
      'L': _solidNoAa(dim(art.light)),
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
    _paintText(canvas, run, bdCentredTextAnchor(box, run.size));
  }

  void _drawStructureTerminals(
    Canvas canvas,
    Rect frame,
    List<({HeapRect box, int bmp})> terminals, {
    Set<Rect> chromeOwnedRects = const {},
    bool disabled = false,
  }) {
    Color dim(Color c) => disabled ? bdDimDisabled(c) : c;
    for (final t in terminals) {
      final box = Rect.fromLTWH(
        frame.left + t.box.left,
        frame.top + t.box.top,
        t.box.width.toDouble(),
        t.box.height.toDouble(),
      );
      if (chromeOwnedRects.contains(box)) continue;
      if (box.width == 16 &&
          box.height == 16 &&
          (t.bmp == _bmpCount || t.bmp == _bmpIteration)) {
        _drawLoopGlyphTerminal(
          canvas,
          box,
          t.bmp == _bmpCount ? _forLoopNGlyph : _forLoopIGlyph,
          disabled: disabled,
        );
        continue;
      }
      if (box.width == 16 && box.height == 16 && t.bmp == _bmpConditional) {
        _drawConditionalTerminal(canvas, box, disabled: disabled);
        continue;
      }
      final border = switch (t.bmp) {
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
      switch (t.bmp) {
        case _bmpIteration:
          _drawGlyphText(canvas, box, 'i', dim(_loopBlue));
        case _bmpCount:
          _drawGlyphText(canvas, box, 'N', dim(_loopBlue));
        case _bmpCaseSelector:
          _drawGlyphText(canvas, box, '?', border);
        case _bmpLeftShiftRegister || _bmpRightShiftRegister:
          final c = box.center;
          final tri = t.bmp == _bmpLeftShiftRegister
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

  void _drawSmallClusterBox(Canvas canvas, BdObject object, Rect rect) {
    final tint = _dimFor(object.oid, switch (object.resolvedType) {
      final resolved? when resolved.members.isNotEmpty => _clusterTint(
        resolved.members,
      ),
      _ => labviewTypeColor(object.typeKind),
    });
    canvas.drawRect(rect, _solidNoAa(tint));
    canvas.drawRect(rect.deflate(1), _solidNoAa(Colors.white));
    canvas.drawRect(rect.deflate(2), _solidNoAa(tint));
    canvas.drawRect(rect.deflate(3), _solidNoAa(Colors.white));
    if (scene.diagram.byId[object.parentOid ?? -1]?.objectClass !=
        BdObjectClass.constant) {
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
      !identical(old.primIconsGrey, primIconsGrey) ||
      !identical(old.style, style) ||
      old.iconFilterQuality != iconFilterQuality ||
      old.canvasScale != canvasScale ||
      old.drawDotGrid != drawDotGrid ||
      old.origin != origin;
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.origin,
    required this.selected,
    required this.members,
    this.diagram,
    this.canvasScale = 1,
  });

  final Offset origin;
  final BdObject? selected;
  final Set<BdObject> members;
  final BdDiagram? diagram;

  final double canvasScale;

  Rect _rectOf(BdObject o) {
    final bounds = o.absBounds!;
    final rect = Rect.fromLTRB(
      bounds.left - origin.dx,
      bounds.top - origin.dy,
      bounds.right - origin.dx,
      bounds.bottom - origin.dy,
    );
    final key = loadedPrimIconIdOf(o, diagram: diagram);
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
        if (member.absBounds != null)
          canvas.drawRect(_rectOf(member).inflate(1.5), mp);
      }
    }
    final sel = selected;
    if (sel != null && sel.absBounds != null) {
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
      !identical(old.diagram, diagram) ||
      !identical(old.selected, selected) ||
      old.members.length != members.length ||
      !old.members.containsAll(members) ||
      old.canvasScale != canvasScale;
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({
    required this.object,
    required this.onClose,
    this.members = const {},
    this.diagram,
    this.table,
  });
  final BdObject object;
  final VoidCallback onClose;
  final BdDiagram? diagram;
  final DiagramScene? table;

  final Set<BdObject> members;

  static String _contentLabel(BdObject o) {
    final label = o.label?.trim();
    return (label != null && label.isNotEmpty) ? label : o.objectClass.label;
  }

  @override
  Widget build(BuildContext context) {
    final bounds = object.absBounds;
    final cls = object.objectClass;
    final conf = cls.confidence == ClassConfidence.confirmed
        ? ''
        : ' (${cls.confidence.name})';
    return HeapDetailsCard(
      swatch: switch (table?.byOid[object.oid]) {
        final drawn? => _objectColor(drawn),
        null => _kindColor(LwClassRole.unknown),
      },
      title:
          object.label ??
          (!cls.isUnknown
              ? cls.label
              : switch (object.category) {
                  BdObjectKind.node => 'Node',
                  BdObjectKind.structure => 'Structure',
                  BdObjectKind.terminal => 'Terminal',
                  _ => cls.label,
                }),
      subtitle:
          '${cls.label}$conf · class 0x${object.kind.toRadixString(16)} · oid ${object.oid}'
          '${(table?.byOid[object.oid]?.labelHidden ?? false) ? ' · hidden' : ''}'
          '${switch (object.frames) {
            final frames? => ' · shows frame ${frames.visibleFrameIndex + 1}',
            null => '',
          }}'
          '${_iconStatusSuffix(object, diagram)}'
          '${object.typeKind != ViTypeKind.unknown ? ' · type ${object.typeKind.name}' : ''}'
          '${bounds != null ? ' · ${bounds.width}×${bounds.height} @(${bounds.left},${bounds.top})' : ''}'
          '${object.parentOid != null ? ' · parent ${object.parentOid}' : ''}',
      details: [
        if (_primDetail(object, diagram) case final prim?)
          detailLine('primitive', prim),
        if (object.items.isNotEmpty)
          detailLine(
            'values',
            object.items.take(8).join(', ') +
                (object.items.length > 8 ? ', …' : ''),
          ),
        for (final help
            in table?.textsOf(object.oid, LwObjectTextKind.help) ??
                const <String>[])
          if (stripHelpMarkup(help).isNotEmpty)
            detailLine('help', stripHelpMarkup(help)),
        for (final tip
            in table?.textsOf(object.oid, LwObjectTextKind.tip) ??
                const <String>[])
          if (stripHelpMarkup(tip).isNotEmpty)
            detailLine('tip', stripHelpMarkup(tip)),
        if (object.constant?.text case final text? when text.isNotEmpty)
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
  final ({
    Map<BdObjectClass, int> structuresByClass,
    List<String> labeledNodes,
    int nodeCount,
    Map<ClassConfidence, int> confidence,
  })
  outline;

  final List<String> linkedSubVis;

  @override
  Widget build(BuildContext context) {
    final structs = outline.structuresByClass.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final labeledNodes = outline.labeledNodes;
    if (structs.isEmpty &&
        labeledNodes.isEmpty &&
        linkedSubVis.isEmpty &&
        outline.confidence.isEmpty) {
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
                  Text('${entry.key.label} ×${entry.value}', style: muted),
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
          if (outline.confidence.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                spacing: 10,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Class confidence:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${outline.confidence[ClassConfidence.confirmed] ?? 0} confirmed',
                    style: muted,
                  ),
                  Text(
                    '${outline.confidence[ClassConfidence.inferred] ?? 0} inferred',
                    style: muted,
                  ),
                  Text(
                    '${outline.confidence[ClassConfidence.kindOnly] ?? 0} guessed',
                    style: muted,
                  ),
                ],
              ),
            ),
            const Text(
              '(how solid each object’s classification is — not dataflow / execution order)',
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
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
              'VI icon (${icon.tag})',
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
