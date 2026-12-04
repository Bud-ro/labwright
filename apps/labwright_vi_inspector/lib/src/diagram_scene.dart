import 'dart:isolate';
import 'dart:ui' show Rect;

import 'package:labwright_rsrc/labwright_rsrc.dart';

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

  Rect get rect => drawRect ?? bounds ?? Rect.zero;
  bool get drawn => drawRect != null;
  bool get disabled => flags.has(LwDrawFlags.disabled);
  bool get errorCase => flags.has(LwDrawFlags.errorCase);
  bool get labelHidden => label?.hidden ?? false;
}

final class SceneMark {
  const SceneMark({
    required this.object,
    required this.rect,
    required this.flags,
  });

  final SceneObject object;
  final Rect rect;
  final LwDrawFlags flags;
}

final class DiagramScene {
  DiagramScene._(
    this.objects,
    this.drawn,
    this.wireTerminals,
    this.glyphs,
    this.shellWraps,
    this.texts,
  ) : byOid = {for (final o in objects.reversed) o.oid: o};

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
  final Map<int, SceneObject> byOid;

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
      if (flags.has(LwDrawFlags.shellWrap) ||
          flags.has(LwDrawFlags.wireTerminal) ||
          flags.has(LwDrawFlags.glyph)) {
        marks.add((o, rect, flags));
      } else {
        drawOf[o] = (rect, flags);
        order.add(o);
      }
    }
    final objects = <SceneObject>[
      for (var o = root; o < end; o++) _object(o, labelOf[o], drawOf[o]),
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
    return DiagramScene._(
      objects,
      drawn,
      wireTerminals,
      glyphs,
      shellWraps,
      texts,
    );
  }

  SceneObject _object(int o, SceneLabel? label, (Rect, LwDrawFlags)? draw) {
    final rows = doc.objects;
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
