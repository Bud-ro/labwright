import 'dart:isolate';
import 'dart:ui' show Offset, Rect;

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';

const int scenePlainLabelInset = 1;
const int _wideLabelInset = 2;

final class SceneLabel {
  const SceneLabel({required this.flags, required this.cellHeight});

  final LwLabelFlags flags;
  final int? cellHeight;

  bool get hidden => flags.has(LwLabelFlags.hidden);
  bool get centred => flags.has(LwLabelFlags.centred);
  bool get noBacking => flags.has(LwLabelFlags.noBacking);
  bool get bold => flags.has(LwLabelFlags.bold);
  int get inset =>
      flags.has(LwLabelFlags.inset) ? _wideLabelInset : scenePlainLabelInset;
}

final class SceneStructure {
  const SceneStructure({
    required this.kind,
    required this.frames,
    required this.shownDisabled,
    this.shown,
  });

  final LwStructureKind kind;
  final List<int> frames;
  final bool shownDisabled;
  final int? shown;
}

final class SceneConstant {
  const SceneConstant({
    required this.kind,
    required this.integer,
    this.elementCode,
    this.pathBase,
    this.pathParts = const [],
    required this.number,
    required this.text,
    required this.format,
    this.firstShown = 0,
    this.elements = const [],
    this.dims = const [],
  });

  final LwConstantKind kind;
  final int? elementCode;
  final LwPathBase? pathBase;
  final List<String> pathParts;
  final int integer;
  final double number;
  final String text;
  final String? format;
  final int firstShown;
  final List<SceneConstant> elements;
  final List<int> dims;

  num? get numeric => switch (kind) {
    LwConstantKind.integer => integer,
    LwConstantKind.float => number,
    LwConstantKind.undecoded ||
    LwConstantKind.boolean ||
    LwConstantKind.text ||
    LwConstantKind.path ||
    LwConstantKind.array ||
    LwConstantKind.cluster ||
    LwConstantKind.refnum ||
    LwConstantKind.timestamp => null,
  };

  bool? get boolean => kind == LwConstantKind.boolean ? integer != 0 : null;

  String? get string => switch (kind) {
    LwConstantKind.text => text,
    LwConstantKind.path
        when pathBase == LwPathBase.relative && pathParts.isNotEmpty =>
      pathParts.join(_pathSeparator),
    LwConstantKind.undecoded ||
    LwConstantKind.integer ||
    LwConstantKind.float ||
    LwConstantKind.boolean ||
    LwConstantKind.path ||
    LwConstantKind.array ||
    LwConstantKind.cluster ||
    LwConstantKind.refnum ||
    LwConstantKind.timestamp => null,
  };
}

const String _pathSeparator = r'\';

final class SceneNode {
  const SceneNode({
    required this.kind,
    required this.what,
    required this.variant,
    this.subViName,
    this.picture,
  });

  final LwNodeKind kind;
  final int what;
  final int variant;
  final String? subViName;
  final int? picture;
}

final class SceneObject {
  const SceneObject({
    required this.index,
    required this.oid,
    required this.parent,
    required this.parentOid,
    required this.end,
    required this.classCode,
    required this.role,
    required this.bounds,
    required this.objFlags,
    required this.background,
    required this.foreground,
    required this.content,
    required this.chrome,
    required this.carries,
    required this.carriesBasis,
    required this.text,
    required this.shortText,
    required this.label,
    required this.drawRect,
    required this.flags,
    this.structure,
    this.isFrame = false,
    this.constant,
    this.indicator,
    this.typeCode,
    this.elementTypeCode,
    this.members = const [],
    this.errorCluster = false,
    this.typeName,
    this.node,
    this.terminalRect,
  });

  final int index;
  final int oid;
  final int? parent;
  final int? parentOid;
  final int end;
  final int classCode;
  final LwClassRole role;
  final Rect? bounds;
  final int objFlags;
  final int? background;
  final int? foreground;
  final int? content;
  final int? chrome;
  final int carries;
  final LwCarriesBasis carriesBasis;
  final String text;
  final int shortText;
  final SceneLabel? label;
  final Rect? drawRect;
  final LwDrawFlags flags;
  final SceneStructure? structure;
  final bool isFrame;
  final SceneConstant? constant;
  final bool? indicator;
  final int? typeCode;
  final int? elementTypeCode;
  final List<int> members;
  final bool errorCluster;
  final String? typeName;
  final SceneNode? node;
  final Rect? terminalRect;

  LwDiagramClass? get diagramClass => LwDiagramClass.of(classCode);
  Rect get rect => drawRect ?? bounds ?? Rect.zero;
  bool get drawn => drawRect != null;
  bool get disabled => flags.has(LwDrawFlags.disabled);
  bool get errorCase => flags.has(LwDrawFlags.errorCase);
  bool get labelHidden => label?.hidden ?? false;
}

final class SceneSegment {
  const SceneSegment(this.from, this.to, this.fromJunction, this.toJunction);

  final Offset from;
  final Offset to;
  final LwJunction fromJunction;
  final LwJunction toJunction;
}

final class SceneWireEnd {
  const SceneWireEnd({
    required this.oid,
    required this.rect,
    required this.attach,
    this.anchor,
    this.meets,
    this.placed = LwEndPlacement.none,
    this.heading = Offset.zero,
    this.behind = false,
  });

  final int oid;
  final Rect? rect;
  final Offset? attach;
  final Rect? anchor;
  final Rect? meets;
  final LwEndPlacement placed;
  final Offset heading;
  final bool behind;
}

final class SceneType {
  const SceneType({
    required this.code,
    this.element,
    this.members = const [],
    this.errorCluster = false,
  });

  final int code;
  final SceneType? element;
  final List<int> members;
  final bool errorCluster;
}

final class SceneWire {
  const SceneWire({
    required this.oid,
    required this.typeCode,
    required this.dimensions,
    required this.known,
    required this.fidelity,
    required this.source,
    required this.ends,
    required this.segments,
    this.depth = 0,
    this.type,
    this.net = 0,
    this.netType,
    this.netCarries = 0,
    this.netFlags = const LwNetFlags(0),
  });

  final int oid;
  final int typeCode;
  final int dimensions;
  final LwWireKnown known;
  final LwRouteFidelity fidelity;
  final int? source;
  final List<SceneWireEnd> ends;
  final List<SceneSegment> segments;
  final int depth;
  final SceneType? type;
  final int net;
  final SceneType? netType;
  final int netCarries;
  final LwNetFlags netFlags;

  bool get stubbed => ends.any(
    (e) =>
        e.placed == LwEndPlacement.stubStraight ||
        e.placed == LwEndPlacement.stubBent,
  );
}

final class SceneMark {
  const SceneMark({
    required this.object,
    required this.rect,
    required this.flags,
    this.part = LwDrawPart.whole,
    this.wire,
    this.target,
    this.targetRect,
    this.glyph,
    this.borderRole,
  });

  final SceneObject object;
  final Rect rect;
  final LwDrawFlags flags;
  final LwDrawPart part;
  final SceneWire? wire;
  final SceneObject? target;
  final Rect? targetRect;
  final int? glyph;
  final LwTerminalRole? borderRole;
}

final class DiagramScene {
  DiagramScene._(
    this.objects,
    this.drawn,
    this.wireTerminals,
    this.glyphs,
    this.shellWraps,
    this.texts, [
    this.wires = const [],
    this.paint = const [],
    this.versionMajor,
  ]) : byOid = {for (final o in objects.reversed) o.oid: o},
       wireOf = {for (final w in wires) w.oid: w};

  static final empty = DiagramScene._(
    const [],
    const [],
    const [],
    const [],
    const {},
    const {},
  );

  factory DiagramScene.assemble({
    required List<SceneObject> objects,
    required List<SceneObject> drawn,
  }) => DiagramScene._(objects, drawn, const [], const [], const {}, const {});

  factory DiagramScene.of(RsrcDocument doc) {
    if (doc.summaries.length == 0) return empty;
    final root = doc.summaries.diagram(0);
    if (root == lwNone) return empty;
    return _SceneBuilder(doc, root).build();
  }

  static Future<DiagramScene> load(RsrcDocument doc) {
    final shared = doc.share();
    return Isolate.run(() {
      final received = RsrcDocument.receive(shared);
      try {
        return DiagramScene.of(received);
      } finally {
        received.dispose();
      }
    });
  }

  final List<SceneObject> objects;
  final List<SceneObject> drawn;
  final List<SceneMark> wireTerminals;
  final List<SceneMark> glyphs;
  final Map<int, List<Rect>> shellWraps;
  final Map<int, List<(LwObjectTextKind, String)>> texts;
  final List<SceneWire> wires;
  final List<SceneMark> paint;
  final int? versionMajor;
  final Map<int, SceneObject> byOid;
  final Map<int, SceneWire> wireOf;

  bool get isEmpty => objects.isEmpty;

  SceneObject? parentOf(SceneObject o) =>
      o.parent == null ? null : objects[o.parent!];

  Iterable<SceneObject> childrenOf(SceneObject o) sync* {
    for (var c = o.index + 1; c < o.end; c = objects[c].end) {
      yield objects[c];
    }
  }

  List<String> textsOf(int oid, LwObjectTextKind kind) => [
    for (final (k, t) in texts[oid] ?? const <(LwObjectTextKind, String)>[])
      if (k == kind) t,
  ];
}

int? _color(int value) => value == lwNone ? null : value;

const int _byteBits = 8;
const int _typedefLimit = 16;
const int _byteMask = 0xff;

String sceneShortText(int packed) {
  final codes = <int>[];
  for (var v = packed; v != 0; v >>= _byteBits) {
    codes.add(v & _byteMask);
  }
  return String.fromCharCodes(codes.reversed);
}

String sceneText(String label, int shortText) {
  final text = label.isEmpty && shortText != 0
      ? sceneShortText(shortText)
      : label;
  return text.contains('\r')
      ? text.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
      : text;
}

final class _SceneBuilder {
  _SceneBuilder(this.doc, this.root) : end = doc.objects.end(root);

  final RsrcDocument doc;
  final int root;
  final int end;

  bool _inside(int row) => row >= root && row < end;

  DiagramScene build() {
    final rows = doc.objects;
    final labelOf = <int, SceneLabel>{};
    final labels = doc.labels;
    for (var l = 0; l < labels.length; l++) {
      final o = labels.object(l);
      if (!_inside(o)) continue;
      final font = labels.font(l);
      labelOf[o] = SceneLabel(
        flags: LwLabelFlags(labels.flags(l)),
        cellHeight: font == lwNone ? null : doc.fonts.resolvedSize(font),
      );
    }
    final draws = doc.draws;
    final drawOf = <int, (Rect, LwDrawFlags)>{};
    final order = <int>[];
    final marks = <(int, Rect, LwDrawFlags)>[];
    final rowsInOrder = <(int, Rect, LwDrawFlags, LwDrawPart, int)>[];
    for (var d = 0; d < draws.length; d++) {
      final o = draws.object(d);
      if (!_inside(o)) continue;
      final flags = LwDrawFlags(draws.flags(d));
      final rect = Rect.fromLTRB(
        draws.left(d).toDouble(),
        draws.top(d).toDouble(),
        draws.right(d).toDouble(),
        draws.bottom(d).toDouble(),
      );
      rowsInOrder.add((o, rect, flags, LwDrawPart.of(draws.part(d)), d));
      if (flags.has(LwDrawFlags.shellWrap) ||
          flags.has(LwDrawFlags.wireTerminal) ||
          flags.has(LwDrawFlags.glyph)) {
        marks.add((o, rect, flags));
      } else if (!drawOf.containsKey(o)) {
        drawOf[o] = (rect, flags);
        order.add(o);
      }
    }
    final structureOf = <int, SceneStructure>{};
    final frameObjects = <int>{};
    final structures = doc.structures;
    final frames = doc.frames;
    for (var s = 0; s < structures.length; s++) {
      final o = structures.object(s);
      if (!_inside(o)) continue;
      final first = structures.framesFirst(s);
      final count = structures.framesCount(s);
      final shown = structures.shown(s);
      structureOf[o] = SceneStructure(
        kind: LwStructureKind.of(structures.kind(s)),
        frames: [
          for (var f = first; f < first + count; f++) frames.object(f) - root,
        ],
        shownDisabled:
            shown != lwNone &&
            LwFrameFlags(frames.flags(shown)).has(LwFrameFlags.frameDisabled),
        shown: shown == lwNone || shown < first || shown >= first + count
            ? null
            : shown - first,
      );
      for (var f = first; f < first + count; f++) {
        final frame = frames.object(f);
        frameObjects.add(frame);
        final holder = rows.parent(frame);
        if (holder != o && holder != lwNone) frameObjects.add(holder);
      }
    }
    final constants = doc.constants;
    final constantOf = <int, SceneConstant>{};
    for (var c = 0; c < constants.length; c++) {
      final o = constants.object(c);
      if (o == lwNone || !_inside(o)) continue;
      constantOf[o] = _constant(constants, c);
    }
    final indicatorOf = <int, bool>{};
    final nodes = doc.nodes;
    final controls = doc.controls;
    final nodeOf = <int, SceneNode>{};
    for (var n = 0; n < nodes.length; n++) {
      final o = nodes.object(n);
      if (!_inside(o)) continue;
      final kind = LwNodeKind.of(nodes.kind(n));
      final what = nodes.what(n);
      nodeOf[o] = SceneNode(
        kind: kind,
        what: what,
        variant: nodes.variant(n),
        subViName: kind == LwNodeKind.subVi && what != lwNone
            ? doc.linkName(what).lastOrNull
            : null,
        picture: kind == LwNodeKind.xnode && what != lwNone
            ? doc.images.picture(what)
            : null,
      );
    }
    for (var n = 0; n < nodes.length; n++) {
      if (LwNodeKind.of(nodes.kind(n)) != LwNodeKind.panelTerminal) continue;
      final c = nodes.what(n);
      if (c == lwNone) continue;
      indicatorOf[nodes.object(n)] = controls.indicator(c) != 0;
    }
    final borderRoleOf = <int, LwTerminalRole>{};
    final terminals = doc.terminals;
    final terminalRectOf = <int, Rect>{};
    for (var t = 0; t < terminals.length; t++) {
      if (!LwTerminalFlags(terminals.flags(t)).has(LwTerminalFlags.hasRect)) {
        continue;
      }
      terminalRectOf.putIfAbsent(
        terminals.object(t),
        () => Rect.fromLTRB(
          terminals.left(t).toDouble(),
          terminals.top(t).toDouble(),
          terminals.right(t).toDouble(),
          terminals.bottom(t).toDouble(),
        ),
      );
    }
    for (var t = 0; t < terminals.length; t++) {
      final b = terminals.border(t);
      if (b == lwNone || !_inside(b)) continue;
      borderRoleOf.putIfAbsent(b, () => LwTerminalRole.of(terminals.role(t)));
    }
    final objects = <SceneObject>[
      for (var o = root; o < end; o++)
        _object(
          o,
          labelOf[o],
          drawOf[o],
          structureOf[o],
          frameObjects.contains(o) && !structureOf.containsKey(o),
          constantOf[o],
          indicatorOf[o],
          nodeOf[o],
          terminalRectOf[o],
        ),
    ];
    final texts = <int, List<(LwObjectTextKind, String)>>{};
    final objectTexts = doc.objectTexts;
    for (var t = 0; t < objectTexts.length; t++) {
      final o = objectTexts.object(t);
      if (!_inside(o)) continue;
      (texts[rows.oid(o)] ??= []).add((
        LwObjectTextKind.values[objectTexts.kind(t)],
        doc.text(objectTexts.text(t)),
      ));
    }
    final drawn = [for (final o in order) objects[o - root]];
    final wireTerminals = <SceneMark>[];
    final glyphs = <SceneMark>[];
    final shellWraps = <int, List<Rect>>{};
    for (final (o, rect, flags) in marks) {
      final object = objects[o - root];
      if (flags.has(LwDrawFlags.shellWrap)) {
        (shellWraps[object.oid] ??= []).add(rect);
      } else if (flags.has(LwDrawFlags.wireTerminal)) {
        wireTerminals.add(SceneMark(object: object, rect: rect, flags: flags));
      } else {
        glyphs.add(SceneMark(object: object, rect: rect, flags: flags));
      }
    }
    final wires = _wires();
    final wireByRow = {for (final (row, wire) in wires) row: wire};
    SceneObject? objectAt(int row) =>
        row == lwNone || !_inside(row) ? null : objects[row - root];
    return DiagramScene._(
      objects,
      drawn,
      wireTerminals,
      glyphs,
      shellWraps,
      texts,
      [for (final (_, wire) in wires) wire],
      [
        for (final (o, rect, flags, part, d) in rowsInOrder)
          SceneMark(
            object: objects[o - root],
            rect: rect,
            flags: flags,
            part: part,
            wire: wireByRow[draws.wire(d)],
            glyph: draws.glyph(d) == lwNone ? null : draws.glyph(d),
            borderRole: flags.has(LwDrawFlags.wireTerminal)
                ? borderRoleOf[o]
                : null,
            target: objectAt(draws.target(d)),
            targetRect: draws.target(d) == lwNone
                ? null
                : Rect.fromLTRB(
                    draws.targetLeft(d).toDouble(),
                    draws.targetTop(d).toDouble(),
                    draws.targetRight(d).toDouble(),
                    draws.targetBottom(d).toDouble(),
                  ),
          ),
      ],
      doc.summaries.length == 0 ? null : doc.summaries.major(0),
    );
  }

  List<int> _memberCodes(int row) {
    final views = doc.typeViews;
    final members = doc.typeMembers;
    final first = views.membersFirst(row);
    return [
      for (var m = first; m < first + views.membersCount(row); m++)
        if (members.type(m) != lwNone)
          doc.types.code(views.resolved(members.type(m))),
    ];
  }

  bool _errorCluster(int row) => LwTypeViewFlags(
    doc.typeViews.flags(row),
  ).has(LwTypeViewFlags.typeViewErrorCluster);

  SceneType? _type(int row, {bool element = true}) {
    if (row == lwNone) return null;
    final views = doc.typeViews;
    final resolved = views.resolved(row);
    final shape = LwTypeShape.of(doc.types.shape(resolved));
    final cluster = shape == LwTypeShape.typeCluster;
    return SceneType(
      code: doc.types.code(resolved),
      element: element ? _type(views.element(row), element: false) : null,
      members: cluster ? _memberCodes(row) : const [],
      errorCluster: cluster && _errorCluster(row),
    );
  }

  List<(int, SceneWire)> _wires() {
    final wires = doc.wires;
    final ends = doc.wireEnds;
    final segments = doc.wireSegments;
    final terminals = doc.terminals;
    return [
      for (var w = 0; w < wires.length; w++)
        if (_inside(wires.object(w)))
          (
            w,
            SceneWire(
              oid: doc.objects.oid(wires.object(w)),
              typeCode: wires.typeCode(w),
              dimensions: wires.dimensions(w),
              known: LwWireKnown(wires.known(w)),
              depth: wires.depth(w),
              type: _type(wires.type(w)),
              net: wires.net(w),
              netType: _type(wires.netType(w)),
              netCarries: wires.netCarries(w),
              netFlags: LwNetFlags(wires.netFlags(w)),
              fidelity: LwRouteFidelity.of(wires.fidelity(w)),
              source: wires.source(w) == lwNone
                  ? null
                  : wires.source(w) - wires.endsFirst(w),
              ends: [
                for (
                  var e = wires.endsFirst(w);
                  e < wires.endsFirst(w) + wires.endsCount(w);
                  e++
                )
                  _end(ends, e, terminals),
              ],
              segments: [
                for (
                  var g = wires.segmentsFirst(w);
                  g < wires.segmentsFirst(w) + wires.segmentsCount(w);
                  g++
                )
                  SceneSegment(
                    Offset(
                      segments.fromX(g).toDouble(),
                      segments.fromY(g).toDouble(),
                    ),
                    Offset(
                      segments.toX(g).toDouble(),
                      segments.toY(g).toDouble(),
                    ),
                    LwJunction.of(segments.fromJunction(g)),
                    LwJunction.of(segments.toJunction(g)),
                  ),
              ],
            ),
          ),
    ];
  }

  SceneWireEnd _end(LwWireEndRows ends, int e, LwTerminalRows terminals) {
    final oid = ends.oid(e);
    final has = LwWireEndHas(ends.has(e));
    final anchor = has.has(LwWireEndHas.anchor)
        ? Rect.fromLTRB(
            ends.anchorLeft(e).toDouble(),
            ends.anchorTop(e).toDouble(),
            ends.anchorRight(e).toDouble(),
            ends.anchorBottom(e).toDouble(),
          )
        : null;
    final meets = has.has(LwWireEndHas.meets)
        ? Rect.fromLTRB(
            ends.meetsLeft(e).toDouble(),
            ends.meetsTop(e).toDouble(),
            ends.meetsRight(e).toDouble(),
            ends.meetsBottom(e).toDouble(),
          )
        : null;
    final placed = LwEndPlacement.of(ends.placed(e));
    final heading = Offset(
      ends.headingX(e).toDouble(),
      ends.headingY(e).toDouble(),
    );
    final behind = has.has(LwWireEndHas.behind);
    final t = ends.terminal(e);
    if (t == lwNone) {
      return SceneWireEnd(
        oid: oid,
        rect: null,
        attach: null,
        anchor: anchor,
        meets: meets,
        placed: placed,
        heading: heading,
        behind: behind,
      );
    }
    final flags = LwTerminalFlags(terminals.flags(t));
    return SceneWireEnd(
      oid: oid,
      rect: flags.has(LwTerminalFlags.hasRect)
          ? Rect.fromLTRB(
              terminals.left(t).toDouble(),
              terminals.top(t).toDouble(),
              terminals.right(t).toDouble(),
              terminals.bottom(t).toDouble(),
            )
          : null,
      attach: flags.has(LwTerminalFlags.hasAttach)
          ? Offset(
              terminals.attachX(t).toDouble(),
              terminals.attachY(t).toDouble(),
            )
          : null,
      anchor: anchor,
      meets: meets,
      placed: placed,
      heading: heading,
      behind: behind,
    );
  }

  SceneObject _object(
    int o,
    SceneLabel? label,
    (Rect, LwDrawFlags)? draw,
    SceneStructure? structure,
    bool isFrame,
    SceneConstant? constant,
    bool? indicator,
    SceneNode? node,
    Rect? terminalRect,
  ) {
    final rows = doc.objects;
    final type = rows.type(o);
    final parent = rows.parent(o);
    return SceneObject(
      index: o - root,
      oid: rows.oid(o),
      parent: parent == lwNone || !_inside(parent) ? null : parent - root,
      parentOid: parent == lwNone ? null : rows.oid(parent),
      end: rows.end(o) - root,
      classCode: rows.classCode(o),
      role: LwClassRole.of(rows.role(o)),
      bounds: rows.hasBounds(o) == 0
          ? null
          : Rect.fromLTRB(
              rows.left(o).toDouble(),
              rows.top(o).toDouble(),
              rows.right(o).toDouble(),
              rows.bottom(o).toDouble(),
            ),
      objFlags: rows.flags(o),
      background: _color(rows.background(o)),
      foreground: _color(rows.foreground(o)),
      content: _color(rows.content(o)),
      chrome: _color(rows.chrome(o)),
      carries: rows.carries(o),
      carriesBasis: LwCarriesBasis.of(rows.carriesBasis(o)),
      text: sceneText(doc.text(rows.label(o)), rows.shortText(o)),
      shortText: rows.shortText(o),
      label: label,
      drawRect: draw?.$1,
      flags: draw?.$2 ?? const LwDrawFlags(0),
      structure: structure,
      isFrame: isFrame,
      constant: constant,
      indicator: indicator,
      typeCode: type == lwNone ? null : doc.types.code(type),
      elementTypeCode: type == lwNone ? null : _elementCode(type),
      members: type == lwNone ? const [] : _members(type),
      errorCluster: type != lwNone && _errorCluster(type),
      typeName: type == lwNone ? null : _typeName(type),
      node: node,
      terminalRect: terminalRect,
    );
  }

  String? _typeName(int row) {
    final types = doc.types;
    for (var hops = 0; hops < _typedefLimit && row != lwNone; hops++) {
      if (types.hasLabel(row) != 0) {
        final label = doc.text(types.label(row)).trim();
        return label.isEmpty ? null : label;
      }
      if (LwTypeShape.of(types.shape(row)) != LwTypeShape.typeTypedef) {
        return null;
      }
      row = types.b(row);
    }
    return null;
  }

  List<int> _members(int row) =>
      LwTypeShape.of(doc.types.shape(row)) == LwTypeShape.typeCluster
      ? _memberCodes(row)
      : const [];

  int? _elementCode(int row) {
    if (LwTypeShape.of(doc.types.shape(row)) != LwTypeShape.typeArray) {
      return null;
    }
    final element = doc.typeViews.element(row);
    return element == lwNone ? null : doc.types.code(element);
  }

  SceneConstant _rowlessElement(num n) => SceneConstant(
    kind: n is double ? LwConstantKind.float : LwConstantKind.integer,
    integer: n is int ? n : 0,
    number: n is double ? n : 0,
    text: '',
    format: null,
  );

  SceneConstant _constant(LwConstantRows constants, int c) {
    final format = constants.format(c);
    final first = constants.elementsFirst(c);
    final dimsFirst = constants.dimsFirst(c);
    return SceneConstant(
      kind: LwConstantKind.of(constants.kind(c)),
      pathBase: LwConstantKind.of(constants.kind(c)) == LwConstantKind.path
          ? LwPathBase.of(constants.pathBase(c))
          : null,
      pathParts: [
        for (
          var t = constants.partsFirst(c);
          t < constants.partsFirst(c) + constants.partsCount(c);
          t++
        )
          doc.text(doc.derivedTexts.text(t)),
      ],
      elementCode: constants.type(c) == lwNone
          ? null
          : _elementCode(constants.type(c)),
      integer: constants.integer(c),
      number: constants.number(c),
      text: doc.text(constants.text(c)),
      format: format == 0 ? null : sceneShortText(format),
      firstShown: constants.firstShown(c),
      elements: [
        for (var e = first; e < first + constants.elementsCount(c); e++)
          _constant(constants, e),
        for (final n in doc.rowlessArrayNumbers(c) ?? const <num>[])
          _rowlessElement(n),
      ],
      dims: [
        for (var d = dimsFirst; d < dimsFirst + constants.dimsCount(c); d++)
          doc.derivedWords.value(d),
      ],
    );
  }
}

Rect sceneContentRect(Iterable<SceneObject> objects, {int margin = 40}) {
  Rect? box;
  for (final o in objects) {
    final r = o.rect;
    box = box == null ? r : box.expandToInclude(r);
  }
  return box == null ? Rect.zero : box.inflate(margin.toDouble());
}
