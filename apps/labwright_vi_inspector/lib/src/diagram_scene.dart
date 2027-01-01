import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:labwright_rsrc/labwright_rsrc.dart';

const int scenePlainLabelInset = 1;
const int _wideLabelInset = 2;
const int _typedefLimit = 16;
const String _pathSeparator = r'\';

enum SceneRole {
  unknown,
  structure,
  frame,
  node,
  terminal,
  terminalCluster,
  wire,
  decoration,
  part,
  control,
}

Rect sceneRect(LwRect r) => Rect.fromLTRB(
  r.left.toDouble(),
  r.top.toDouble(),
  r.right.toDouble(),
  r.bottom.toDouble(),
);

Offset scenePoint(LwPoint p) => Offset(p.h.toDouble(), p.v.toDouble());

bool sceneBounded(LwObject o) {
  final b = o.bounds;
  return b.left != 0 || b.top != 0 || b.right != 0 || b.bottom != 0;
}

Rect? sceneAnchor(LwObject terminal) {
  final h = terminal.terminalHolder;
  if (h != null && h.dcoRef?.kind == LwObjectKind.constant)
    return sceneRect(h.area);
  for (LwObject? at = terminal; at != null; at = at.owner) {
    if (sceneBounded(at) && at.class$ != LwObjectClass.sourceNode) {
      return sceneRect(at.area);
    }
  }
  return null;
}

String sceneText(String label) => label.contains('\r')
    ? label.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
    : label;

final Map<int, int> _systemColors = {
  for (final s in lwCatalog.systemColors) s.index: s.color,
};

int? _rgb(LwColor c) => switch (c.kind) {
  LwColorKind.rgb => c.red << 16 | c.green << 8 | c.blue,
  LwColorKind.system => _systemColors[c.index] ?? c.index,
  LwColorKind.default$ || LwColorKind.transparent => null,
};

LwText? _textOf(LwObject o) => o.part?.textRecField;

String sceneObjectText(LwObject o) {
  final record = o.part?.textRecord;
  if (record != null) return record.runs.join();
  return _textOf(o)?.text ?? '';
}

int? sceneBackground(LwObject o) => switch (o.node?.backgroundColor ??
    o.frame?.backgroundColor ??
    o.part?.backgroundColor ??
    o.arrow?.backgroundColor) {
  final c? => _rgb(c),
  null => null,
};

int? sceneForeground(LwObject o) =>
    switch (o.node?.fgColor ?? o.part?.fgColor ?? o.arrow?.fgColor) {
      final c? => _rgb(c),
      null => null,
    };

int? sceneBorder(LwObject o) =>
    o.control == null ? null : _rgb(o.control!.borderColor);

SceneRole sceneRole(LwObject o) => switch (o.kind) {
  LwObjectKind.arrow => SceneRole.decoration,
  LwObjectKind.constant => SceneRole.unknown,
  LwObjectKind.control =>
    o.class$ == LwObjectClass.array ||
            o.class$ == LwObjectClass.cluster ||
            o.class$ == LwObjectClass.typeDefinition
        ? SceneRole.structure
        : o.class$ == LwObjectClass.polymorphicSelector
        ? SceneRole.unknown
        : SceneRole.terminal,
  LwObjectKind.frame => SceneRole.frame,
  LwObjectKind.label => SceneRole.part,
  LwObjectKind.loop ||
  LwObjectKind.caseStructure ||
  LwObjectKind.inPlaceElementStructure ||
  LwObjectKind.flatSequence ||
  LwObjectKind.pane => SceneRole.structure,
  LwObjectKind.structure =>
    o.class$ == LwObjectClass.xnode || o.class$ == LwObjectClass.timedLoopNode
        ? SceneRole.node
        : SceneRole.structure,
  LwObjectKind.node =>
    o.class$ == LwObjectClass.sourceNode ? SceneRole.wire : SceneRole.node,
  LwObjectKind.primitive ||
  LwObjectKind.compoundArithmetic ||
  LwObjectKind.bundleByName ||
  LwObjectKind.borderNode ||
  LwObjectKind.subVi ||
  LwObjectKind.variable ||
  LwObjectKind.viServerReference ||
  LwObjectKind.callLibrary ||
  LwObjectKind.propertyNode ||
  LwObjectKind.invokeNode => SceneRole.node,
  LwObjectKind.part =>
    o.class$ == LwObjectClass.chrome
        ? SceneRole.decoration
        : SceneRole.terminal,
  LwObjectKind.pictureItemPart => SceneRole.terminalCluster,
  LwObjectKind.terminalHolder ||
  LwObjectKind.terminal ||
  LwObjectKind.compoundArithmeticTerminal ||
  LwObjectKind.buildArrayTerminal ||
  LwObjectKind.conditionalTerminal ||
  LwObjectKind.tunnel ||
  LwObjectKind.shiftRegister ||
  LwObjectKind.propertyItem ||
  LwObjectKind.scale ||
  LwObjectKind.tipStrip ||
  LwObjectKind.expressViPart ||
  LwObjectKind.borderNodePair ||
  LwObjectKind.panelRoot ||
  LwObjectKind.connectorPane ||
  LwObjectKind.annex ||
  LwObjectKind.tabPage ||
  LwObjectKind.controlGroup => SceneRole.terminal,
  LwObjectKind.root => SceneRole.structure,
  LwObjectKind.wire => SceneRole.wire,
  LwObjectKind.dco => SceneRole.control,
  LwObjectKind.listItem => SceneRole.decoration,
  LwObjectKind.other =>
    o.class$ == LwObjectClass.root ? SceneRole.structure : SceneRole.terminal,
};

double _quad(Uint8List b) {
  final sign = b[0] & 0x80 != 0 ? -1.0 : 1.0;
  final exponent = ((b[0] & 0x7f) << 8) | b[1];
  var mantissa = 0.0;
  for (var k = 2; k < 9; k++) {
    mantissa = mantissa * 256 + b[k];
  }
  mantissa /= 72057594037927936.0;
  if (exponent == 0x7fff) {
    return mantissa == 0 ? sign * double.infinity : double.nan;
  }
  if (exponent == 0) return sign * mantissa * math.pow(2, -16382);
  return sign * (1 + mantissa) * math.pow(2, exponent - 16383);
}

num? _number(LwData v) =>
    v.integer ??
    v.single ??
    v.double$ ??
    (v.extended == null ? null : _quad(v.extended!));

final Map<int, LwTypeNumber> _numberOf = {
  for (final row in lwCatalog.typeCodes) row.code.value: row.number,
};

final class SceneConstant {
  SceneConstant._(this.value, this.type, {this.format, this.firstShown = 0});

  final LwData value;
  final LwType? type;
  final String? format;
  final int firstShown;

  late final LwType? _resolved = type?.resolved;

  bool get isArray => value.kind == LwDataKind.array;

  int? get elementCode => type?.array?.element.code.value;

  bool get _isBoolean =>
      _resolved?.code == LwTypeCode.boolean ||
      _resolved?.code == LwTypeCode.booleanU16;

  num? get numeric => _isBoolean ? null : _number(value);

  bool? get boolean {
    if (value.boolean case final b?) return b;
    final n = value.integer;
    return _isBoolean && n != null ? n != 0 : null;
  }

  String? get string {
    if (value.text case final t?) return t;
    final p = value.path;
    if (p == null || p.kind != LwPathKind.relative || p.components.isEmpty) {
      return null;
    }
    return p.components.join(_pathSeparator);
  }

  late final List<num>? numbers = _numbers();

  List<num>? _numbers() {
    final a = value.array;
    final element = _resolved?.array?.element;
    if (a == null || element == null) return null;
    if (!a.elements.every((e) => _number(e) != null)) return null;
    final resolved = element.resolved.code;
    final number = resolved == LwTypeCode.boolean
        ? LwTypeNumber.u8
        : _numberOf[resolved.value] ?? LwTypeNumber.none;
    final data = ByteData.sublistView(a.numbers);
    final width = switch (number) {
      LwTypeNumber.i8 || LwTypeNumber.u8 => 1,
      LwTypeNumber.i16 || LwTypeNumber.u16 => 2,
      LwTypeNumber.i32 || LwTypeNumber.u32 || LwTypeNumber.single => 4,
      LwTypeNumber.i64 || LwTypeNumber.u64 || LwTypeNumber.double$ => 8,
      _ => 0,
    };
    return [
      if (width > 0)
        for (var k = 0; k + width <= a.numbers.length; k += width)
          switch (number) {
            LwTypeNumber.i8 => data.getInt8(k),
            LwTypeNumber.i16 => data.getInt16(k, Endian.host),
            LwTypeNumber.i32 => data.getInt32(k, Endian.host),
            LwTypeNumber.i64 => data.getInt64(k, Endian.host),
            LwTypeNumber.u8 => data.getUint8(k),
            LwTypeNumber.u16 => data.getUint16(k, Endian.host),
            LwTypeNumber.u32 => data.getUint32(k, Endian.host),
            LwTypeNumber.u64 => data.getUint64(k, Endian.host),
            LwTypeNumber.single => data.getFloat32(k, Endian.host),
            _ => data.getFloat64(k, Endian.host),
          },
      for (final e in a.elements) _number(e)!,
    ];
  }

  List<int> get dims => value.array?.dimensions.toList() ?? const [];

  List<SceneConstant> get members {
    final c = value.cluster;
    if (c == null) return const [];
    final types = _resolved?.cluster?.members;
    return [
      for (final (k, v) in c.indexed)
        SceneConstant._(v, types != null && k < types.length ? types[k] : null),
    ];
  }
}

final class SceneStructure {
  const SceneStructure({required this.frames, this.shown});

  final List<int> frames;
  final int? shown;
}

final class SceneObject {
  SceneObject._(this.document, this.model, this.index, this.parent);

  final LwDocument document;
  final LwObject model;
  final int index;
  final int? parent;
  late final int end;
  Rect? drawRect;
  LwPaintFlags flags = const LwPaintFlags(0);
  SceneStructure? structure;
  SceneConstant? constant;
  bool isFrame = false;

  int get oid => model.oid;
  int? get parentOid => model.owner?.oid;
  LwObjectClass get cls => model.class$;
  int get classCode => model.class$.value;
  late final SceneRole role = sceneRole(model);
  late final Rect? bounds = sceneBounded(model) ? sceneRect(model.area) : null;
  Rect get rect => drawRect ?? bounds ?? Rect.zero;
  bool get drawn => drawRect != null;
  bool get disabled => flags.disabled;
  late final int? background = sceneBackground(model);
  late final int? foreground = sceneForeground(model);
  late final int? content = switch (_textOf(model)) {
    final t? => _rgb(t.backgroundColor),
    null => null,
  };
  late final int? chrome = model.structure != null
      ? _rgb(model.structure!.structColor)
      : null;

  late final String text = sceneText(_text());

  String _text() {
    if (model.part != null) {
      final own = sceneObjectText(model);
      final owner = model.owner;
      if (own.isEmpty && owner?.class$ == LwObjectClass.panelTerminal) {
        return owner!.terminalHolder!.name;
      }
      return own;
    }
    if (role == SceneRole.node) {
      for (final c in model.children) {
        if (c.class$ != LwObjectClass.textLabel) continue;
        final t = sceneObjectText(c).trim();
        if (t.isNotEmpty) return t;
      }
    }
    return '';
  }

  bool get _textLabel => cls == LwObjectClass.textLabel;
  bool get isLabel => _textLabel || cls == LwObjectClass.caseSelectorLabel;
  LwTextMode? get _mode => _textOf(model)?.mode;
  bool get labelHidden => model.objFlagsLabel?.hidden ?? false;
  bool get labelCentered => _textLabel && (_mode?.centered ?? false);
  bool get labelRight => _textLabel && (_mode?.right ?? false);
  int get labelInset => _textLabel && (_mode?.inset ?? false)
      ? _wideLabelInset
      : scenePlainLabelInset;

  LwFont? get _font {
    if (!isLabel) return null;
    final runs = _textOf(model)?.runs;
    return runs == null || runs.isEmpty ? null : runs.first.font;
  }

  /// The font a label's text is drawn in: the font its first run names, a predefined font as its entry in the
  /// document's fonts, and the entry [_noRunFontEntry] of those where it has no runs.
  static const int _noRunFontEntry = 1;

  LwFont? get labelFace {
    if (!isLabel) return null;
    final fonts = document.doc.vi?.fonts.items ?? const <LwFont>[];
    final runs = _textOf(model)?.runs;
    final named = runs == null || runs.isEmpty ? null : runs.first.font;
    final predefined = named == null
        ? _noRunFontEntry
        : int.tryParse(named.name);
    if (predefined == null) return named;
    return predefined >= 0 && predefined < fonts.length
        ? fonts[predefined]
        : named;
  }

  /// The name of [labelFace], null where it names none.
  String? get labelFontName {
    final name = labelFace?.name;
    return name == null || name.isEmpty || int.tryParse(name) != null
        ? null
        : name;
  }

  bool get labelBold => _font?.weight == LwFontWeight.bold;
  int? get labelCellHeight => _font?.cellHeight;

  late final LwType? type =
      model.typeDescIndex ??
      (cls == LwObjectClass.panelTerminal
          ? model.terminalHolder?.dcoRef?.typeDescIndex
          : null);
  int? get typeCode => type?.code.value;
  int? get elementTypeCode => type?.array?.element.code.value;
  late final int carries =
      (type ??
              (model.kind == LwObjectKind.part ||
                      model.kind == LwObjectKind.pictureItemPart
                  ? model.owner?.typeDescIndex
                  : null))
          ?.code
          .value ??
      0;

  String? get typeName {
    LwType? at = type;
    for (var hops = 0; hops < _typedefLimit && at != null; hops++) {
      if (at.label.isNotEmpty) {
        final label = at.label.trim();
        return label.isEmpty ? null : label;
      }
      at = at.typedef?.base;
    }
    return null;
  }

  bool? get indicator => cls == LwObjectClass.panelTerminal
      ? model.terminalHolder?.dcoRef?.objFlagsDco?.indicator
      : null;

  int? get primResId => model.primitive?.primResId;
  bool get isSubVi => model.subVi != null;
  String? get subViName => model.subVi?.link?.name.lastOrNull;
  LwImage? get image =>
      cls == LwObjectClass.xnode ? model.structure?.image : null;

  Rect? get terminalRect {
    if (model.terminal case final t?) {
      final b = t.termBounds;
      return b.left == 0 && b.top == 0 && b.right == 0 && b.bottom == 0
          ? null
          : sceneRect(t.area);
    }
    final h = model.terminalHolder;
    if (h == null) return null;
    final a = h.area;
    return a.left == a.right && a.top == a.bottom ? null : sceneRect(a);
  }
}

final class DiagramScene {
  DiagramScene._(
    this.document,
    this.objects,
    this.drawn,
    this.paint,
    this.shellWraps,
    this.versionMajor,
  ) : _index = {for (final o in objects) o.model: o.index};

  static final empty = DiagramScene._(
    null,
    const [],
    const [],
    const [],
    const {},
    0,
  );

  factory DiagramScene.of(LwDocument document) {
    final diagram = document.doc.vi?.blockDiagram;
    final root = diagram?.root;
    if (diagram == null || root == null) return empty;
    return _SceneBuilder(document, root, diagram.paint).build();
  }

  final LwDocument? document;
  final List<SceneObject> objects;
  final List<SceneObject> drawn;
  final List<LwPaint> paint;
  final Map<int, List<Rect>> shellWraps;
  final int versionMajor;
  final Map<LwObject, int> _index;

  late final Map<int, SceneObject> byOid = {
    for (final o in objects.reversed) o.oid: o,
  };

  late final List<LwObject> wires = [
    for (final o in objects)
      if (o.model.wire != null) o.model,
  ];

  late final List<LwPaint> wireTerminals = [
    for (final p in paint)
      if (p.flags.wireTerminal) p,
  ];

  late final Map<SceneObject, LwPaint> functionIcons = {
    for (final p in paint)
      if (p.part == LwPaintPart.functionIcon)
        if (of(p.object) case final o?) o: p,
  };

  bool get isEmpty => objects.isEmpty;

  SceneObject? of(LwObject? o) {
    if (o == null) return null;
    final i = _index[o];
    return i == null ? null : objects[i];
  }

  SceneObject? parentOf(SceneObject o) =>
      o.parent == null ? null : objects[o.parent!];

  Iterable<SceneObject> childrenOf(SceneObject o) sync* {
    for (var c = o.index + 1; c < o.end; c = objects[c].end) {
      yield objects[c];
    }
  }
}

final class _SceneBuilder {
  _SceneBuilder(this.document, this.root, this.heapPaint);

  final LwDocument document;
  final LwObject root;
  final List<LwPaint> heapPaint;
  final List<SceneObject> _objects = [];
  final Map<LwObject, int> _index = {};

  void _walk(LwObject o, int? parent) {
    final at = _objects.length;
    final object = SceneObject._(document, o, at, parent);
    _objects.add(object);
    _index[o] = at;
    for (final c in o.children) {
      _walk(c, at);
    }
    object.end = _objects.length;
  }

  DiagramScene build() {
    _walk(root, null);
    final drawn = <SceneObject>[];
    final shellWraps = <int, List<Rect>>{};
    final paint = heapPaint;
    for (final p in paint) {
      final at = _index[p.object];
      if (at == null) continue;
      final o = _objects[at];
      final flags = p.flags;
      if (flags.shellWrap) {
        (shellWraps[o.oid] ??= []).add(sceneRect(p.rect));
      } else if (!flags.wireTerminal &&
          !flags.glyph &&
          p.part != LwPaintPart.coercionDot &&
          p.part != LwPaintPart.fill &&
          p.part != LwPaintPart.strip &&
          p.part != LwPaintPart.pattern &&
          p.part != LwPaintPart.rowArrow &&
          p.part != LwPaintPart.element &&
          o.drawRect == null) {
        o.drawRect = sceneRect(p.rect);
        o.flags = flags;
        drawn.add(o);
      }
    }
    for (final o in _objects) {
      _structure(o);
      if (o.model.constant case final c?) {
        final value = SceneConstant._(
          c.constValue,
          o.model.typeDescIndex,
          format: _format(o.model),
          firstShown: _firstShown(o.model),
        );
        o.constant = value;
        _members(o.index, value);
      }
    }
    return DiagramScene._(
      document,
      _objects,
      drawn,
      paint,
      shellWraps,
      document.doc.vi?.version?.major ?? 0,
    );
  }

  void _structure(SceneObject o) {
    final s = o.model.structure;
    if (s == null || !_hasFrames(o.cls)) return;
    final frames = <LwObject>[
      ...s.frames,
      for (final f
          in o.model.flatSequence?.sequenceFrames ?? const <LwObject>[])
        ...?f.structure?.frames,
    ];
    final at = s.shown == null ? -1 : frames.indexOf(s.shown!);
    final shown = at < 0 ? null : at;
    o.structure = SceneStructure(
      frames: [for (final f in frames) _index[f]!],
      shown: shown,
    );
    for (final f in frames) {
      final frame = _objects[_index[f]!];
      frame.isFrame = true;
      final holder = frame.parent;
      if (holder != null && holder != o.index) _objects[holder].isFrame = true;
    }
  }

  static bool _hasFrames(LwObjectClass c) =>
      c == LwObjectClass.forLoop ||
      c == LwObjectClass.whileLoop ||
      c == LwObjectClass.caseStructure ||
      c == LwObjectClass.stackedSequence ||
      c == LwObjectClass.flatSequence ||
      c == LwObjectClass.disableStructure ||
      c == LwObjectClass.eventStructure ||
      c == LwObjectClass.timedLoop ||
      c == LwObjectClass.inPlaceElementStructure ||
      c == LwObjectClass.mathScriptNode;

  void _members(int at, SceneConstant c) {
    final values = c.members;
    if (values.isEmpty) return;
    int? display;
    for (var k = at; k < _objects[at].end; k++) {
      if (_objects[k].cls == LwObjectClass.cluster) {
        display = k;
        break;
      }
    }
    if (display == null) return;
    final controls =
        _objects[display].model.control?.memberList ?? const <LwObject>[];
    if (controls.length != values.length) return;
    for (final (k, control) in controls.indexed) {
      final m = _index[control];
      if (m == null) continue;
      _objects[m].constant = values[k];
      _members(m, values[k]);
    }
  }

  static String? _format(LwObject c) {
    for (final t in c.children) {
      for (final p in t.children) {
        if (p.class$ != LwObjectClass.numericDisplay) continue;
        final f = p.part?.formatStyle ?? '';
        if (f.isNotEmpty) return f;
      }
    }
    String? last;
    void walk(LwObject o) {
      for (final ch in o.children) {
        if (ch.class$ == LwObjectClass.numericDisplay) {
          final f = ch.part?.formatStyle ?? '';
          if (f.isNotEmpty) last = f;
        }
        walk(ch);
      }
    }

    walk(c);
    return last;
  }

  static int _firstShown(LwObject c) {
    for (final shell in c.children) {
      if (shell.class$ != LwObjectClass.array) continue;
      return shell.control?.indexValues.firstOrNull ?? 0;
    }
    return 0;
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
