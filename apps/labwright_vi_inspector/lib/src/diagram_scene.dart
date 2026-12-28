import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:labwright_rsrc/labwright_rsrc.dart' as old;
import 'package:labwright_rsrc/next.dart';

const int scenePlainLabelInset = 1;
const int _wideLabelInset = 2;

final class SceneLabel {
  const SceneLabel({required this.flags, required this.cellHeight});

  final old.LwLabelFlags flags;
  final int? cellHeight;

  bool get hidden => flags.has(old.LwLabelFlags.hidden);
  bool get centered => flags.has(old.LwLabelFlags.centered);
  bool get bold => flags.has(old.LwLabelFlags.bold);
  int get inset => flags.has(old.LwLabelFlags.inset)
      ? _wideLabelInset
      : scenePlainLabelInset;
}

final class SceneStructure {
  const SceneStructure({
    required this.kind,
    required this.frames,
    required this.shownDisabled,
    this.shown,
  });

  final old.LwStructureKind kind;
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

  final old.LwConstantKind kind;
  final int? elementCode;
  final old.LwPathBase? pathBase;
  final List<String> pathParts;
  final int integer;
  final double number;
  final String text;
  final String? format;
  final int firstShown;
  final List<SceneConstant> elements;
  final List<int> dims;

  num? get numeric => switch (kind) {
    old.LwConstantKind.integer => integer,
    old.LwConstantKind.float => number,
    old.LwConstantKind.undecoded ||
    old.LwConstantKind.boolean ||
    old.LwConstantKind.text ||
    old.LwConstantKind.path ||
    old.LwConstantKind.array ||
    old.LwConstantKind.cluster ||
    old.LwConstantKind.refnum ||
    old.LwConstantKind.timestamp ||
    old.LwConstantKind.typeDefault ||
    old.LwConstantKind.complex => null,
  };

  bool? get boolean => kind == old.LwConstantKind.boolean ? integer != 0 : null;

  String? get string => switch (kind) {
    old.LwConstantKind.text => text,
    old.LwConstantKind.path
        when pathBase == old.LwPathBase.relative && pathParts.isNotEmpty =>
      pathParts.join(_pathSeparator),
    old.LwConstantKind.undecoded ||
    old.LwConstantKind.integer ||
    old.LwConstantKind.float ||
    old.LwConstantKind.boolean ||
    old.LwConstantKind.path ||
    old.LwConstantKind.array ||
    old.LwConstantKind.cluster ||
    old.LwConstantKind.refnum ||
    old.LwConstantKind.timestamp ||
    old.LwConstantKind.typeDefault ||
    old.LwConstantKind.complex => null,
  };
}

const String _pathSeparator = r'\';

final class SceneNode {
  const SceneNode({
    required this.kind,
    required this.what,
    required this.variant,
    this.subViName,
    this.image,
  });

  final old.LwNodeKind kind;
  final int what;
  final int variant;
  final String? subViName;
  final LwImage? image;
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
  final old.LwClassRole role;
  final Rect? bounds;
  final int objFlags;
  final int? background;
  final int? foreground;
  final int? content;
  final int? chrome;
  final int carries;
  final old.LwCarriesBasis carriesBasis;
  final String text;
  final SceneLabel? label;
  final Rect? drawRect;
  final old.LwDrawFlags flags;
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

  old.LwDiagramClass? get diagramClass => old.LwDiagramClass.of(classCode);
  Rect get rect => drawRect ?? bounds ?? Rect.zero;
  bool get drawn => drawRect != null;
  bool get disabled => flags.has(old.LwDrawFlags.disabled);
  bool get errorCase => flags.has(old.LwDrawFlags.errorCase);
  bool get labelHidden => label?.hidden ?? false;
}

final class SceneSegment {
  const SceneSegment(this.from, this.to, this.fromJunction, this.toJunction);

  final Offset from;
  final Offset to;
  final old.LwJunction fromJunction;
  final old.LwJunction toJunction;
}

final class SceneWireEnd {
  const SceneWireEnd({
    required this.oid,
    required this.rect,
    required this.attach,
    this.anchor,
    this.meets,
    this.placed = old.LwEndPlacement.none,
    this.heading = Offset.zero,
    this.behind = false,
  });

  final int oid;
  final Rect? rect;
  final Offset? attach;
  final Rect? anchor;
  final Rect? meets;
  final old.LwEndPlacement placed;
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
    this.netFlags = const old.LwNetFlags(0),
  });

  final int oid;
  final int typeCode;
  final int dimensions;
  final old.LwWireFlags known;
  final old.LwRouteFidelity fidelity;
  final int? source;
  final List<SceneWireEnd> ends;
  final List<SceneSegment> segments;
  final int depth;
  final SceneType? type;
  final int net;
  final SceneType? netType;
  final int netCarries;
  final old.LwNetFlags netFlags;

  bool get stubbed => ends.any(
    (e) =>
        e.placed == old.LwEndPlacement.stubStraight ||
        e.placed == old.LwEndPlacement.stubBent,
  );
}

final class SceneMark {
  const SceneMark({
    required this.object,
    required this.rect,
    required this.flags,
    this.part = old.LwDrawPart.whole,
    this.wire,
    this.target,
    this.targetRect,
    this.glyph,
    this.borderRole,
  });

  final SceneObject object;
  final Rect rect;
  final old.LwDrawFlags flags;
  final old.LwDrawPart part;
  final SceneWire? wire;
  final SceneObject? target;
  final Rect? targetRect;
  final int? glyph;
  final old.LwTerminalRole? borderRole;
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
    this.document,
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

  factory DiagramScene.of(LwDocument document) {
    final diagram = document.doc.blockDiagram;
    if (diagram == null) return empty;
    return _SceneBuilder(document, diagram).build();
  }

  final List<SceneObject> objects;
  final List<SceneObject> drawn;
  final List<SceneMark> wireTerminals;
  final List<SceneMark> glyphs;
  final Map<int, List<Rect>> shellWraps;
  final Map<int, List<(old.LwObjectTextKind, String)>> texts;
  final List<SceneWire> wires;
  final List<SceneMark> paint;
  final int? versionMajor;
  final LwDocument? document;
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

  List<String> textsOf(int oid, old.LwObjectTextKind kind) => [
    for (final (k, t) in texts[oid] ?? const <(old.LwObjectTextKind, String)>[])
      if (k == kind) t,
  ];
}

int? _rgb(LwColor c) {
  final value = c.bits;
  final rgb = value & 0xffffff;
  if (value == 0 || value == 1 || (rgb == 0 && value >> 24 == 1)) return null;
  return rgb;
}

int? _fieldColor(LwObject o, LwFieldId id) {
  for (final f in o.rest) {
    if (f.id == id) {
      final v = f.value;
      final bits =
          v.color?.bits ?? (v.number == null ? null : v.number! & 0xffffffff);
      return bits == null || bits == 0 ? bits : _rgb(LwColor(bits));
    }
  }
  return null;
}

const int _typedefLimit = 16;

String sceneText(String label) => label.contains('\r')
    ? label.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
    : label;

String sceneObjectText(LwObject o) => _ownText(o);

int? sceneBackground(LwObject o) => switch (o.kind) {
  LwKind.node ||
  LwKind.primitive ||
  LwKind.subVi ||
  LwKind.variable ||
  LwKind.callLibrary ||
  LwKind.propertyNode ||
  LwKind.invokeNode ||
  LwKind.structure ||
  LwKind.loop ||
  LwKind.flatSequence ||
  LwKind.caseStructure => _rgb(o.node!.backgroundColor),
  LwKind.frame => _rgb(o.frame!.backgroundColor),
  LwKind.label => _rgb(o.label!.backgroundColor),
  LwKind.part => _rgb(o.part!.backgroundColor),
  LwKind.arrow => _rgb(o.arrow!.backgroundColor),
  _ => _fieldColor(o, LwFieldId.backgroundColor),
};

int? sceneForeground(LwObject o) => switch (o.kind) {
  LwKind.node ||
  LwKind.primitive ||
  LwKind.subVi ||
  LwKind.variable ||
  LwKind.callLibrary ||
  LwKind.propertyNode ||
  LwKind.invokeNode ||
  LwKind.structure ||
  LwKind.loop ||
  LwKind.flatSequence ||
  LwKind.caseStructure => _rgb(o.node!.fgColor),
  LwKind.label => _rgb(o.label!.fgColor),
  LwKind.part => _rgb(o.part!.fgColor),
  LwKind.arrow => _rgb(o.arrow!.fgColor),
  _ => _fieldColor(o, LwFieldId.fgColor),
};

int? sceneBorder(LwObject o) => o.control == null
    ? _fieldColor(o, LwFieldId.borderColor)
    : _rgb(o.control!.borderColor);

LwText? _textOf(LwObject o) => o.label?.textRecField ?? o.part?.textRecField;

String _ownText(LwObject o) {
  final record = o.label?.textRecord ?? o.part?.textRecord;
  if (record != null) return record.runs.join();
  return _textOf(o)?.text ?? '';
}

old.LwClassRole _role(LwObject o) => switch (o.kind) {
  LwKind.arrow => old.LwClassRole.decoration,
  LwKind.constant => old.LwClassRole.unknown,
  LwKind.control =>
    o.class$ == LwClass.array ||
            o.class$ == LwClass.cluster ||
            o.class$ == LwClass.typeDefinition
        ? old.LwClassRole.structure
        : old.LwClassRole.terminal,
  LwKind.frame => old.LwClassRole.frame,
  LwKind.label => old.LwClassRole.part,
  LwKind.loop ||
  LwKind.caseStructure ||
  LwKind.flatSequence ||
  LwKind.pane => old.LwClassRole.structure,
  LwKind.structure =>
    o.class$ == LwClass.xnode || o.class$ == LwClass.timedLoopNode
        ? old.LwClassRole.node
        : old.LwClassRole.structure,
  LwKind.node =>
    o.class$ == LwClass.sourceNode
        ? old.LwClassRole.wire
        : old.LwClassRole.node,
  LwKind.primitive ||
  LwKind.subVi ||
  LwKind.variable ||
  LwKind.callLibrary ||
  LwKind.propertyNode ||
  LwKind.invokeNode => old.LwClassRole.node,
  LwKind.part =>
    o.class$ == LwClass.chrome
        ? old.LwClassRole.decoration
        : o.class$ == LwClass.terminalCluster
        ? old.LwClassRole.terminalCluster
        : old.LwClassRole.terminal,
  LwKind.terminalHolder ||
  LwKind.terminal ||
  LwKind.tunnel ||
  LwKind.shiftRegister ||
  LwKind.propertyItem ||
  LwKind.tipStrip => old.LwClassRole.terminal,
  LwKind.wire => old.LwClassRole.wire,
  LwKind.dco => old.LwClassRole.control,
  LwKind.other =>
    o.class$ == LwClass.root
        ? old.LwClassRole.structure
        : o.class$ == LwClass.listItem
        ? old.LwClassRole.decoration
        : o.class$ == LwClass.polymorphicSelector
        ? old.LwClassRole.unknown
        : old.LwClassRole.terminal,
};

old.LwStructureKind? _structureKind(LwClass c) => switch (c) {
  LwClass.forLoop => old.LwStructureKind.for$,
  LwClass.whileLoop => old.LwStructureKind.while$,
  LwClass.caseStructure => old.LwStructureKind.case$,
  LwClass.stackedSequence => old.LwStructureKind.stackedSequence,
  LwClass.flatSequence => old.LwStructureKind.flatSequence,
  LwClass.disableStructure => old.LwStructureKind.disable,
  LwClass.eventStructure => old.LwStructureKind.event,
  LwClass.timedLoop => old.LwStructureKind.timedLoop,
  LwClass.inPlaceElementStructure => old.LwStructureKind.inPlace,
  LwClass.mathScriptNode => old.LwStructureKind.mathScript,
  _ => null,
};

bool _framed(LwClass c) =>
    c == LwClass.caseStructure ||
    c == LwClass.disableStructure ||
    c == LwClass.eventStructure ||
    c == LwClass.stackedSequence;

LwType _resolved(LwType t) {
  var at = t;
  for (var hops = 0; hops < _typedefLimit; hops++) {
    final d = at.typedef;
    if (d == null) return at;
    at = d.base;
  }
  return at;
}

bool _isErrorCluster(LwType t) {
  final c = _resolved(t).cluster;
  if (c == null || _resolved(t).code != LwTypeCode.cluster) return false;
  final m = c.members;
  if (m.length != 3) return false;
  final a = _resolved(m[0]).code.value, b = _resolved(m[1]).code.value;
  final s = _resolved(m[2]).code.value;
  return (a == LwTypeCode.boolean.value || a == LwTypeCode.booleanU16.value) &&
      b == LwTypeCode.i32.value &&
      s == LwTypeCode.string.value;
}

final class _SceneBuilder {
  _SceneBuilder(this.document, this.heap) : doc = document.doc;

  final LwDocument document;
  final LwDoc doc;
  final LwHeap heap;
  final List<LwObject> _pre = [];
  final List<int> _parent = [];
  final List<int> _ends = [];
  final Map<int, int> _index = {};

  void _walk(LwObject o, int parent) {
    final i = _pre.length;
    _pre.add(o);
    _parent.add(parent);
    _ends.add(0);
    _index[o.address] = i;
    for (final c in o.children) {
      _walk(c, i);
    }
    _ends[i] = _pre.length;
  }

  int? _at(LwObject? o) => o == null ? null : _index[o.address];

  DiagramScene build() {
    _walk(heap.root, -1);
    final paint = heap.paint;
    final drawOf = <int, (Rect, old.LwDrawFlags)>{};
    final order = <int>[];
    final marks = <(int, Rect, old.LwDrawFlags)>[];
    final rows = <(int, Rect, old.LwDrawFlags, old.LwDrawPart, LwPaint)>[];
    for (final p in paint) {
      final o = _at(p.object);
      if (o == null) continue;
      final flags = old.LwDrawFlags(p.flags.bits);
      final rect = _rect(p.rect);
      rows.add((o, rect, flags, old.LwDrawPart.values[p.part.index], p));
      if (flags.has(old.LwDrawFlags.shellWrap) ||
          flags.has(old.LwDrawFlags.wireTerminal) ||
          flags.has(old.LwDrawFlags.glyph)) {
        marks.add((o, rect, flags));
      } else if (!drawOf.containsKey(o)) {
        drawOf[o] = (rect, flags);
        order.add(o);
      }
    }
    final frameObjects = <int>{};
    final structureOf = <int, SceneStructure>{};
    for (final (i, o) in _pre.indexed) {
      final s = o.structure;
      if (s == null) continue;
      final kind = _structureKind(o.class$);
      if (kind == null) continue;
      final frames = <LwObject>[
        ...s.frames,
        for (final f in o.flatSequence?.sequenceFrames ?? const <LwObject>[])
          ...?f.structure?.frames,
      ];
      int? shown;
      if (_framed(o.class$)) {
        final at = s.dIdx & 0x7fffffff;
        if (at < frames.length) shown = at;
      } else if (frames.length == 1) {
        shown = 0;
      }
      structureOf[i] = SceneStructure(
        kind: kind,
        frames: [for (final f in frames) _at(f)!],
        shownDisabled:
            shown != null &&
            o.class$ == LwClass.disableStructure &&
            _showsDisabled(o),
        shown: shown,
      );
      for (final f in frames) {
        final fi = _at(f)!;
        frameObjects.add(fi);
        final holder = _parent[fi];
        if (holder != i && holder >= 0) frameObjects.add(holder);
      }
    }
    final constantOf = <int, SceneConstant>{};
    for (final (i, o) in _pre.indexed) {
      if (o.constant == null) continue;
      final c = _constant(o);
      constantOf[i] = c;
      _members(i, c, constantOf);
    }
    final objects = <SceneObject>[
      for (final (i, o) in _pre.indexed)
        _object(
          i,
          o,
          drawOf[i],
          structureOf[i],
          frameObjects.contains(i) && !structureOf.containsKey(i),
          constantOf[i],
        ),
    ];
    final drawn = [for (final o in order) objects[o]];
    final wireTerminals = <SceneMark>[];
    final glyphs = <SceneMark>[];
    final shellWraps = <int, List<Rect>>{};
    for (final (o, rect, flags) in marks) {
      final object = objects[o];
      if (flags.has(old.LwDrawFlags.shellWrap)) {
        (shellWraps[object.oid] ??= []).add(rect);
      } else if (flags.has(old.LwDrawFlags.wireTerminal)) {
        wireTerminals.add(SceneMark(object: object, rect: rect, flags: flags));
      } else {
        glyphs.add(SceneMark(object: object, rect: rect, flags: flags));
      }
    }
    final wires = <int, SceneWire>{};
    for (final (i, o) in _pre.indexed) {
      if (o.wire case final w?) wires[i] = _wire(o, w);
    }
    final texts = <int, List<(old.LwObjectTextKind, String)>>{};
    return DiagramScene._(
      objects,
      drawn,
      wireTerminals,
      glyphs,
      shellWraps,
      texts,
      wires.values.toList(),
      [
        for (final (o, rect, flags, part, p) in rows)
          SceneMark(
            object: objects[o],
            rect: rect,
            flags: flags,
            part: part,
            wire: p.wire == null ? null : wires[_at(p.wire)],
            glyph: flags.has(old.LwDrawFlags.glyph)
                ? _pre[o].terminal?.termBMPs
                : null,
            borderRole: flags.has(old.LwDrawFlags.wireTerminal)
                ? _borderRole(_pre[o])
                : null,
            target: _at(p.target) == null ? null : objects[_at(p.target)!],
            targetRect: p.target == null ? null : _rect(p.targetRect),
          ),
      ],
      doc.version?.major ?? 0,
      document,
    );
  }

  static Rect _rect(LwRect r) => Rect.fromLTRB(
    r.left.toDouble(),
    r.top.toDouble(),
    r.right.toDouble(),
    r.bottom.toDouble(),
  );

  static bool _bounded(LwObject o) {
    final b = o.bounds;
    return b.left != 0 || b.top != 0 || b.right != 0 || b.bottom != 0;
  }

  static bool _showsDisabled(LwObject o) {
    for (final c in o.children) {
      if (c.class$ == LwClass.caseSelectorLabel) {
        return _ownText(c).trim().toLowerCase() == 'disabled';
      }
    }
    return false;
  }

  static old.LwTerminalRole? _borderRole(LwObject o) {
    final holders = o.terminal?.terminals;
    if (holders == null || holders.isEmpty) return null;
    return switch (holders.first.terminalHolder?.role) {
      LwTerminalHolderRole.tunnel => old.LwTerminalRole.tunnel,
      LwTerminalHolderRole.sequenceTunnel => old.LwTerminalRole.sequenceTunnel,
      LwTerminalHolderRole.frameTunnel => old.LwTerminalRole.frameTunnel,
      LwTerminalHolderRole.shiftLeft => old.LwTerminalRole.shiftLeft,
      LwTerminalHolderRole.shiftRight => old.LwTerminalRole.shiftRight,
      LwTerminalHolderRole.iteration => old.LwTerminalRole.iteration,
      LwTerminalHolderRole.count => old.LwTerminalRole.count,
      LwTerminalHolderRole.loopCondition => old.LwTerminalRole.loopCondition,
      LwTerminalHolderRole.tunnelCondition =>
        old.LwTerminalRole.tunnelCondition,
      LwTerminalHolderRole.selector => old.LwTerminalRole.selector,
      _ => old.LwTerminalRole.plain,
    };
  }

  SceneLabel? _label(LwObject o) {
    if (o.class$ != LwClass.textLabel &&
        o.class$ != LwClass.caseSelectorLabel) {
      return null;
    }
    var bits = 0;
    final text = _textOf(o);
    if (o.class$ == LwClass.textLabel) {
      if (o.objFlags.labelHidden) bits |= old.LwLabelFlags.hidden.bits;
      if (o.objFlags.labelNoBacking) bits |= old.LwLabelFlags.noBacking.bits;
      final mode = text?.mode ?? 0;
      if (mode & 0x20 != 0) bits |= old.LwLabelFlags.centered.bits;
      if (mode & 0x800000 != 0) bits |= old.LwLabelFlags.inset.bits;
    }
    int? cell;
    final runs = text?.runs ?? const <LwFontRun>[];
    final fonts = doc.fonts?.items;
    if (runs.isNotEmpty && fonts != null) {
      final at = runs.first.font + 3;
      if (at < fonts.length) {
        final f = fonts[at];
        if (f.weight == 1000) bits |= old.LwLabelFlags.bold.bits;
        cell = f.unknown10;
      }
    }
    return SceneLabel(flags: old.LwLabelFlags(bits), cellHeight: cell);
  }

  String _text(int i, LwObject o) {
    if (o.kind == LwKind.label || o.kind == LwKind.part) {
      final own = _ownText(o);
      final holder = o.owner?.terminalHolder;
      if (own.isEmpty &&
          holder != null &&
          o.owner!.class$ == LwClass.panelTerminal)
        return holder.name;
      return own;
    }
    if (_role(o) == old.LwClassRole.node) {
      for (final c in o.children) {
        if (c.class$ != LwClass.textLabel) continue;
        final t = _ownText(c).trim();
        if (t.isNotEmpty) return t;
      }
    }
    return '';
  }

  SceneNode? _node(LwObject o) {
    if (o.primitive case final p?) {
      final id = p.primResID;
      final variant = id == 8070
          ? (o.objFlags.readLines ? 1 << 26 : 0)
          : id == 1166
          ? (o.objFlags.convertLegacy ? 1 << 22 : 0)
          : 0;
      return SceneNode(
        kind: old.LwNodeKind.primitive,
        what: id,
        variant: variant,
      );
    }
    if (o.subVi case final s?) {
      return SceneNode(
        kind: old.LwNodeKind.subVi,
        what: s.link == null ? old.lwNone : 0,
        variant: 0,
        subViName: s.link?.name.lastOrNull,
      );
    }
    if (o.class$ == LwClass.panelTerminal) {
      return const SceneNode(
        kind: old.LwNodeKind.panelTerminal,
        what: 0,
        variant: 0,
      );
    }
    if (o.class$ == LwClass.xnode) {
      return SceneNode(
        kind: old.LwNodeKind.xnode,
        what: 0,
        variant: 0,
        image: o.structure?.image,
      );
    }
    if (o.class$ == LwClass.constant) {
      return const SceneNode(
        kind: old.LwNodeKind.constant,
        what: 0,
        variant: 0,
      );
    }
    if (o.structure != null && _structureKind(o.class$) != null) {
      return const SceneNode(
        kind: old.LwNodeKind.structure,
        what: 0,
        variant: 0,
      );
    }
    if (o.callLibrary != null) {
      return const SceneNode(
        kind: old.LwNodeKind.foreignCall,
        what: 0,
        variant: 0,
      );
    }
    if (_role(o) == old.LwClassRole.node) {
      return const SceneNode(kind: old.LwNodeKind.other, what: 0, variant: 0);
    }
    return null;
  }

  Rect? _terminalRect(LwObject o) {
    if (o.terminal case final t?) {
      final b = t.termBounds;
      if (b.left == 0 && b.top == 0 && b.right == 0 && b.bottom == 0)
        return null;
      return _rect(t.area);
    }
    if (o.terminalHolder case final h?) {
      final a = h.area;
      if (a.left == a.right && a.top == a.bottom) return null;
      return _rect(a);
    }
    return null;
  }

  SceneObject _object(
    int i,
    LwObject o,
    (Rect, old.LwDrawFlags)? draw,
    SceneStructure? structure,
    bool isFrame,
    SceneConstant? constant,
  ) {
    final type = _typeOf(o);
    final parent = _parent[i];
    final role = _role(o);
    final code =
        (type ?? (o.kind == LwKind.part ? o.owner?.typeDescIndex : null))
            ?.code
            .value;
    final carries = code ?? 0;
    final r = _resolved;
    return SceneObject(
      index: i,
      oid: o.oid,
      parent: parent < 0 ? null : parent,
      parentOid: parent < 0 ? null : _pre[parent].oid,
      end: _ends[i],
      classCode: o.class$.value,
      role: role,
      bounds: _bounded(o) ? _rect(o.area) : null,
      objFlags: o.objFlags.bits,
      background: sceneBackground(o),
      foreground: sceneForeground(o),
      content: switch (_textOf(o)) {
        final t? => _rgb(t.backgroundColor),
        null => _fieldColor(o, LwFieldId.contentColor),
      },
      chrome: o.structure != null
          ? _rgb(o.structure!.structColor)
          : _fieldColor(o, LwFieldId.structColor),
      carries: carries,
      carriesBasis: code == null
          ? old.LwCarriesBasis.unknown
          : old.LwCarriesBasis.type,
      text: sceneText(_text(i, o)),
      label: _label(o),
      drawRect: draw?.$1,
      flags: draw?.$2 ?? const old.LwDrawFlags(0),
      structure: structure,
      isFrame: isFrame,
      constant: constant,
      indicator: o.class$ == LwClass.panelTerminal
          ? o.terminalHolder?.dcoRef?.objFlags.indicator
          : null,
      typeCode: type?.code.value,
      elementTypeCode: type?.array?.element.code.value,
      members: type == null ? const [] : _memberCodes(type),
      errorCluster:
          type != null &&
          _isErrorCluster(type) &&
          r(type).code == LwTypeCode.cluster &&
          type.cluster != null,
      typeName: type == null ? null : _typeName(type),
      node: _node(o),
      terminalRect: _terminalRect(o),
    );
  }

  static LwType? _typeOf(LwObject o) =>
      o.typeDescIndex ??
      (o.class$ == LwClass.panelTerminal
          ? o.terminalHolder?.dcoRef?.typeDescIndex
          : null);

  static List<int> _memberCodes(LwType t) {
    final c = t.cluster;
    if (c == null) return const [];
    return [for (final m in c.members) _resolved(m).code.value];
  }

  static String? _typeName(LwType t) {
    LwType? at = t;
    for (var hops = 0; hops < _typedefLimit && at != null; hops++) {
      if (at.label.isNotEmpty) {
        final label = at.label.trim();
        return label.isEmpty ? null : label;
      }
      at = at.typedef?.base;
    }
    return null;
  }

  static SceneType? _type(LwType? t, {bool element = true}) {
    if (t == null) return null;
    final r = _resolved(t);
    return SceneType(
      code: r.code.value,
      element: element ? _type(t.array?.element, element: false) : null,
      members: r.cluster == null ? const [] : _memberCodes(r),
      errorCluster: _isErrorCluster(t),
    );
  }

  SceneWire _wire(LwObject o, LwWire w) {
    final kind = w.lastSignalKind;
    final known = kind.bits != 0;
    final dims = _arrayDims(kind);
    var flags = 0;
    if (known) flags |= old.LwWireFlags.hasTypeCode.bits;
    if (known && dims != null) flags |= old.LwWireFlags.hasDimensions.bits;
    final terminals = w.terminals;
    final ends = w.ends;
    final net = w.net?.wire;
    var error = false;
    for (final t in [...terminals, ...?net?.terminals]) {
      final type = t?.typeDescIndex ?? t?.terminalHolder?.dcoRef?.typeDescIndex;
      if (type != null && _isErrorCluster(type)) error = true;
    }
    final source = w.source;
    return SceneWire(
      oid: o.oid,
      typeCode: kind.code.value,
      dimensions: dims ?? 0,
      known: old.LwWireFlags(flags),
      fidelity: w.segments.isEmpty
          ? old.LwRouteFidelity.none
          : old.LwRouteFidelity.closed,
      source: source == null ? null : terminals.indexOf(source),
      depth: kind.depth,
      type: _type(w.type),
      netType: _type(net?.type ?? w.type),
      netFlags: old.LwNetFlags(error ? 1 : 0),
      ends: [
        for (final t in terminals)
          if (t != null) _end(t, ends),
      ],
      segments: [
        for (final g in w.segments)
          SceneSegment(
            Offset(g.from.h.toDouble(), g.from.v.toDouble()),
            Offset(g.to.h.toDouble(), g.to.v.toDouble()),
            old.LwJunction.values[g.fromFork.index],
            old.LwJunction.values[g.toFork.index],
          ),
      ],
    );
  }

  static double _quad(Uint8List b) {
    final sign = b[0] & 0x80 != 0 ? -1.0 : 1.0;
    final exponent = ((b[0] & 0x7f) << 8) | b[1];
    var mantissa = 0.0;
    for (var k = 2; k < 9; k++) {
      mantissa = mantissa * 256 + b[k];
    }
    mantissa /= 72057594037927936.0;
    if (exponent == 0x7fff)
      return mantissa == 0 ? sign * double.infinity : double.nan;
    if (exponent == 0) return sign * mantissa * math.pow(2, -16382);
    return sign * (1 + mantissa) * math.pow(2, exponent - 16383);
  }

  static int? _arrayDims(LwSignalKind k) {
    final base = switch (k.code.value) {
      >= 0x01 && <= 0x0e || 0x15 || 0x16 || 0x17 || 0x20 || 0x21 => 1,
      0x30 || 0x32 || 0x33 => 2,
      0x50 || 0x51 || 0x53 || 0x54 => 3,
      _ => null,
    };
    if (base == null) return k.depth == 1 ? 0 : null;
    return k.depth < base ? null : k.depth - base;
  }

  SceneWireEnd _end(LwObject t, List<LwEnd> ends) {
    final h = t.terminalHolder;
    LwEnd? found;
    for (final e in ends) {
      if (e.terminal == t) found = e;
    }
    final area = h?.area;
    final rect =
        area == null || (area.left == area.right && area.top == area.bottom)
        ? null
        : _rect(area);
    Offset heading = Offset.zero;
    if (found != null) {
      final g = found.heading;
      heading = Offset(
        g.left
            ? -1
            : g.right
            ? 1
            : 0,
        g.up
            ? -1
            : g.down
            ? 1
            : 0,
      );
    }
    return SceneWireEnd(
      oid: t.oid,
      rect: rect,
      attach: rect == null
          ? null
          : Offset(h!.attach.h.toDouble(), h.attach.v.toDouble()),
      anchor: _anchor(t),
      meets: rect,
      placed: found == null
          ? old.LwEndPlacement.none
          : old.LwEndPlacement.route,
      heading: heading,
    );
  }

  static Rect? _anchor(LwObject e) {
    final h = e.terminalHolder;
    if (h != null && h.dcoRef?.kind == LwKind.constant) return _rect(h.area);
    LwObject? at = e;
    while (at != null) {
      if (_bounded(at) && at.class$ != LwClass.sourceNode)
        return _rect(at.area);
      at = at.owner;
    }
    return null;
  }

  void _members(int at, SceneConstant c, Map<int, SceneConstant> out) {
    if (c.kind != old.LwConstantKind.cluster) return;
    int? display;
    for (var k = at; k < _ends[at]; k++) {
      if (_pre[k].class$ == LwClass.cluster) {
        display = k;
        break;
      }
    }
    if (display == null) return;
    for (final f in _pre[display].rest) {
      if (f.id != LwFieldId.memberList) continue;
      final items = f.value.list?.items ?? const <LwItem>[];
      final refs = [for (final i in items) i.value.reference];
      if (refs.length != c.elements.length) return;
      for (final (k, r) in refs.indexed) {
        final m = _at(r);
        if (m == null) continue;
        out[m] = c.elements[k];
        _members(m, c.elements[k], out);
      }
      return;
    }
  }

  static String? _format(LwObject c) {
    for (final t in c.children) {
      for (final p in t.children) {
        if (p.class$ == LwClass.numericDisplay) {
          final f = p.part?.formatStyle ?? '';
          if (f.isNotEmpty) return f;
        }
      }
    }
    String? last;
    void walk(LwObject o) {
      for (final ch in o.children) {
        if (ch.class$ == LwClass.numericDisplay) {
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
      if (shell.class$ != LwClass.array) continue;
      for (final f in shell.rest) {
        if (f.id.value != 0x215) continue;
        final items = f.value.list?.items;
        if (items == null || items.isEmpty) return 0;
        return items.first.value.number ?? 0;
      }
      return 0;
    }
    return 0;
  }

  SceneConstant _constant(LwObject o) {
    final c = o.constant!;
    final element = o.typeDescIndex?.array?.element;
    return _value(
      c.constValue,
      o.typeDescIndex,
      elementCode: element?.code.value,
      format: _format(o),
      firstShown: _firstShown(o),
    );
  }

  static SceneConstant _value(
    LwValue v,
    LwType? type, {
    int? elementCode,
    String? format,
    int firstShown = 0,
  }) {
    SceneConstant of(
      old.LwConstantKind kind, {
      int integer = 0,
      double number = 0,
      String text = '',
    }) => SceneConstant(
      kind: kind,
      integer: integer,
      number: number,
      text: text,
      format: format,
      elementCode: elementCode,
      firstShown: firstShown,
    );
    switch (v.kind) {
      case LwValueKind.integer:
        return of(old.LwConstantKind.integer, integer: v.integer!);
      case LwValueKind.number:
        final code = type == null ? 0 : _resolved(type).code.value;
        if (code == LwTypeCode.boolean.value ||
            code == LwTypeCode.booleanU16.value) {
          return of(
            old.LwConstantKind.boolean,
            integer: v.number! != 0 ? 1 : 0,
          );
        }
        return of(old.LwConstantKind.integer, integer: v.number!);
      case LwValueKind.single:
        return of(old.LwConstantKind.float, number: v.single!);
      case LwValueKind.double$:
        return of(old.LwConstantKind.float, number: v.double$!);
      case LwValueKind.extended:
        return of(old.LwConstantKind.float, number: _quad(v.extended!));
      case LwValueKind.boolean:
        return of(old.LwConstantKind.boolean, integer: v.boolean! ? 1 : 0);
      case LwValueKind.text:
        return of(old.LwConstantKind.text, text: v.text!);
      case LwValueKind.path:
        final p = v.path!;
        return SceneConstant(
          kind: old.LwConstantKind.path,
          integer: 0,
          number: 0,
          text: '',
          format: format,
          pathBase: p.kind == LwPathKind.relative
              ? old.LwPathBase.relative
              : p.kind == LwPathKind.absolute
              ? old.LwPathBase.absolute
              : old.LwPathBase.none,
          pathParts: p.components.toList(),
        );
      case LwValueKind.array:
        final a = v.array!;
        final elementType = type == null
            ? null
            : _resolved(type).array?.element;
        final els = <SceneConstant>[];
        final numbers = a.numbers;
        if (numbers.isNotEmpty && elementType != null) {
          final code = _resolved(elementType).code;
          final data = ByteData.sublistView(numbers);
          final width = switch (code.value) {
            0x01 || 0x05 || 0x15 => 1,
            0x02 || 0x06 || 0x16 || 0x20 => 2,
            0x03 || 0x07 || 0x17 || 0x09 => 4,
            0x04 || 0x08 || 0x0a => 8,
            0x21 => 1,
            _ => 0,
          };
          if (width > 0) {
            for (var k = 0; k + width <= numbers.length; k += width) {
              final n = switch (code.value) {
                0x01 => data.getInt8(k),
                0x02 => data.getInt16(k, Endian.host),
                0x03 => data.getInt32(k, Endian.host),
                0x04 => data.getInt64(k, Endian.host),
                0x05 || 0x15 || 0x21 => data.getUint8(k),
                0x06 || 0x16 || 0x20 => data.getUint16(k, Endian.host),
                0x07 || 0x17 => data.getUint32(k, Endian.host),
                0x08 => data.getUint64(k, Endian.host),
                0x09 => data.getFloat32(k, Endian.host),
                _ => data.getFloat64(k, Endian.host),
              };
              els.add(
                n is double
                    ? SceneConstant(
                        kind: old.LwConstantKind.float,
                        integer: 0,
                        number: n,
                        text: '',
                        format: null,
                      )
                    : SceneConstant(
                        kind: old.LwConstantKind.integer,
                        integer: n as int,
                        number: 0,
                        text: '',
                        format: null,
                      ),
              );
            }
          }
        }
        for (final e in a.elements) {
          els.add(_value(e, elementType));
        }
        return SceneConstant(
          kind: old.LwConstantKind.array,
          integer: 0,
          number: 0,
          text: '',
          format: format,
          elementCode: elementCode,
          firstShown: firstShown,
          elements: els,
          dims: a.dimensions.toList(),
        );
      case LwValueKind.cluster:
        final members = type == null ? null : _resolved(type).cluster?.members;
        return SceneConstant(
          kind: old.LwConstantKind.cluster,
          integer: 0,
          number: 0,
          text: '',
          format: format,
          elements: [
            for (final (k, e) in v.cluster!.indexed)
              _value(
                e,
                members != null && k < members.length ? members[k] : null,
              ),
          ],
        );
      case LwValueKind.refnum:
        return of(old.LwConstantKind.refnum);
      case LwValueKind.timestamp:
        return of(old.LwConstantKind.timestamp);
      case LwValueKind.complexSingle || LwValueKind.complexDouble:
        return of(old.LwConstantKind.complex);
      default:
        return of(old.LwConstantKind.undecoded);
    }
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
