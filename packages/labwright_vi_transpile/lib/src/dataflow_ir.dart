import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'declare.dart';
import 'lv_type.dart';
import 'prim_op.dart';
import 'subvi.dart';
import 'type_map.dart';
import 'wire_type.dart';

enum LvConditionalPolarity { stopIfTrue, continueIfTrue }

enum LvStructureKind { forLoop, whileLoop, caseStructure, disableStructure, flatSequence, inPlaceElement }

enum LvTerminalRole {
  iteration,

  conditional,

  count,

  leftShiftRegister,

  rightShiftRegister,

  loopTunnel,

  caseTunnel,

  selector,

  /// A Flat Sequence frame's tunnel to the enclosing diagram.
  sequenceTunnel,

  /// A Flat Sequence frame's tunnel to the adjacent frame, whose outer endpoints the two frames'
  /// records wire to each other.
  sequenceBorder,

  disableTunnel,

  /// A plain tunnel on an In Place Element structure's border.
  inPlaceTunnel,

  /// The boolean condition terminal of a loop's conditional output tunnel, inner side only.
  tunnelCondition,

  /// An In Place Element border node's array terminal: its outer side is the structure's array
  /// holder, its inner side is unwired.
  inPlaceArray,

  /// An In Place Element border node's index terminal, outer side only.
  inPlaceIndex,

  /// An In Place Element border node's element terminal, inner side only: a source on the left
  /// node, a sink on the right.
  inPlaceElement,
}

enum LvRefusalKind {
  wireDirection,

  wireType,

  typeDeclaration,

  primitive,

  foreignCall,

  constantValue,

  structure,

  caseSelector,

  tunnelIndexing,

  tunnelCoercion,

  unwiredTerminal,

  cycle,

  endpointBinding,

  unboundValue,

  subViCall,

  noDiagram,
}

class LvRefusal {
  const LvRefusal(this.kind, this.detail, {this.oid});

  final LvRefusalKind kind;

  final String detail;

  final int? oid;

  @override
  String toString() => '${kind.name}: $detail${oid == null ? '' : ' (oid $oid)'}';
}

class LvRefusedException implements Exception {
  const LvRefusedException(this.refusal);

  final LvRefusal refusal;

  @override
  String toString() => 'LvRefusedException($refusal)';
}

Never lvRefuse(LvRefusalKind kind, String detail, {int? oid}) =>
    throw LvRefusedException(LvRefusal(kind, detail, oid: oid));

class LvEdge {
  const LvEdge({required this.signalOid, required this.source, required this.sinks, required this.type});

  final int signalOid;

  final int source;

  final List<int> sinks;

  final LvWireType type;
}

sealed class LvUnit {
  const LvUnit();

  int get oid;

  List<int> get inputPorts;

  List<int> get outputPorts;
}

class LvPrimUnit extends LvUnit {
  const LvPrimUnit({
    required this.oid,
    required this.classCode,
    required this.op,
    required this.primResId,
    required this.label,
    required this.inputPorts,
    required this.outputPorts,
    required this.portRoleFlags,
    required this.portDrawnTop,
    required this.nodeFlags,
    required this.portMemberName,
  });

  @override
  final int oid;

  final int classCode;

  final PrimOp? op;

  final int? primResId;

  final String? label;

  @override
  final List<int> inputPorts;

  @override
  final List<int> outputPorts;

  final Map<int, int> portRoleFlags;

  final Map<int, int> portDrawnTop;

  final int? nodeFlags;

  final Map<int, String> portMemberName;
}

String lvForeignCallDetail(RsrcDocument doc, int node) {
  final symbol = doc.nodes.text(node);
  final entry = symbol.isEmpty ? null : doc.text(symbol);
  final library = lvForeignCallLibrary(doc, node);
  return 'the diagram calls ${entry == null ? 'an entry point' : '`$entry`'} in '
      '${library == null ? 'a native shared library the node names no path for' : '`$library`'}, '
      'whose behaviour is not in the VI';
}

String? lvForeignCallLibrary(RsrcDocument doc, int node) {
  final nodes = doc.nodes;
  final first = nodes.pathPartsFirst(node);
  final count = nodes.pathPartsCount(node);
  if (count == 0) return null;
  return [for (var i = first; i < first + count; i++) doc.text(doc.derivedTexts.text(i))].join(r'\');
}

class LvSubViUnit extends LvUnit {
  const LvSubViUnit({
    required this.oid,
    required this.classCode,
    required this.calleeName,
    required this.link,
    required this.linkCandidates,
    required this.panePorts,
    required this.inputPorts,
    required this.outputPorts,
  });

  @override
  final int oid;

  final int classCode;

  final String? calleeName;

  final LvLink? link;

  final int linkCandidates;

  final List<int> panePorts;

  @override
  final List<int> inputPorts;

  @override
  final List<int> outputPorts;

  int? paneIndexOf(int port) {
    final index = panePorts.indexOf(port);
    return index < 0 ? null : index;
  }
}

class LvConstant {
  LvConstant(RsrcDocument doc, int row) {
    final constants = doc.constants;
    switch (constants[row].kind) {
      case LwConstantKind.integer:
        numeric = constants.integer(row);
      case LwConstantKind.float:
        numeric = constants.number(row);
      case LwConstantKind.boolean:
        boolValue = constants.integer(row) != 0;
      case LwConstantKind.text:
        text = doc.text(constants.text(row));
      case LwConstantKind.array:
        final first = constants.elementsFirst(row), count = constants.elementsCount(row);
        final kinds = {for (var e = first; e < first + count; e++) constants[e].kind};
        final dims = [
          for (var d = 0; d < constants.dimsCount(row); d++) doc.derivedWords.value(constants.dimsFirst(row) + d),
        ];
        final rowless = doc.rowlessArrayNumbers(row);
        if (rowless != null) {
          arrayDims = dims;
          array = rowless;
        } else if (constants.integer(row) == 0) {
          arrayDims = dims;
          array = const [];
          textArray = const [];
        } else if (kinds.every((kind) => kind == LwConstantKind.integer || kind == LwConstantKind.float)) {
          arrayDims = dims;
          array = [
            for (var e = first; e < first + count; e++)
              constants[e].kind == LwConstantKind.float ? constants.number(e) : constants.integer(e),
          ];
        } else if (kinds.every((kind) => kind == LwConstantKind.text)) {
          arrayDims = dims;
          textArray = [for (var e = first; e < first + count; e++) doc.text(constants.text(e))];
        }
      case _:
    }
  }

  String? text;

  num? numeric;

  bool? boolValue;

  List<num>? array;

  List<String>? textArray;

  List<int>? arrayDims;
}

class LvConstUnit extends LvUnit {
  const LvConstUnit({required this.oid, required this.port, required this.constant, required this.label});

  @override
  final int oid;

  final int port;

  final LvConstant? constant;

  final String? label;

  @override
  List<int> get inputPorts => const [];

  @override
  List<int> get outputPorts => [port];
}

class LvInterfaceUnit extends LvUnit {
  const LvInterfaceUnit({required this.oid, required this.name, required this.isIndicator, required this.bounds});

  @override
  final int oid;

  final String? name;

  final bool isIndicator;

  final ({int left, int top})? bounds;

  @override
  List<int> get inputPorts => isIndicator ? [oid] : const [];

  @override
  List<int> get outputPorts => isIndicator ? const [] : [oid];
}

class LvStructTerminal {
  const LvStructTerminal({
    required this.oid,
    required this.role,
    required this.outerPort,
    required this.innerPorts,
    required this.autoIndexing,
    required this.partnerOid,
    required this.outerIsSink,
    this.polarity,
  });

  final int oid;

  final LvTerminalRole role;

  final int? outerPort;

  final Map<int, int> innerPorts;

  final bool autoIndexing;

  final int? partnerOid;

  final bool outerIsSink;

  /// A conditional terminal's exit test; null for every other role.
  final LvConditionalPolarity? polarity;
}

enum LvDisableFrame {
  enabled,
  disabled,
  other;

  static LvDisableFrame ofLabel(String? label) => switch (label?.trim().toLowerCase()) {
    'enabled' => enabled,
    'disabled' => disabled,
    _ => other,
  };
}

enum LvCaseLabel {
  isTrue('true'),
  isFalse('false'),
  error('error'),
  noError('no error'),
  other('');

  const LvCaseLabel(this.label);

  final String label;

  static LvCaseLabel ofLabel(String? label) => switch (label?.trim().toLowerCase()) {
    'true' => isTrue,
    'false' => isFalse,
    'error' => error,
    'no error' => noError,
    _ => other,
  };
}

enum LvSelectorBound { single, inclusive, unbounded }

class LvSelectorRange {
  const LvSelectorRange({
    required this.low,
    required this.high,
    required this.lowBound,
    required this.highBound,
    required this.frame,
  });

  final int low;

  final int high;

  final LvSelectorBound? lowBound;

  final LvSelectorBound? highBound;

  final int frame;

  bool get isSingle => lowBound == LvSelectorBound.single && highBound == LvSelectorBound.single;

  bool get isClosed => lowBound == LvSelectorBound.inclusive && highBound == LvSelectorBound.inclusive;
}

/// One Index/Replace Array Elements pair of an In Place Element structure: the array holders on
/// each side and, per element, the index holders and the element ports inside the frame.
class LvInPlaceArrayPair {
  const LvInPlaceArrayPair({required this.arrayIn, required this.arrayOut, required this.elements});

  final int arrayIn;

  final int arrayOut;

  final List<({int indexIn, int indexOut, int elementOut, int elementIn})> elements;
}

/// One Unbundle/Bundle Cluster Elements pair of an In Place Element structure: the cluster
/// holders on each side and, per member read, its name and the element ports inside the frame.
class LvInPlaceClusterPair {
  const LvInPlaceClusterPair({required this.clusterIn, required this.clusterOut, required this.members});

  final int clusterIn;

  final int clusterOut;

  final List<({String name, int elementOut, int elementIn})> members;
}

class LvStructUnit extends LvUnit {
  LvStructUnit({
    required this.oid,
    required this.kind,
    required this.terminals,
    required this.frames,
    required this.displayedFrame,
    required this.displayedCase,
    this.selectorRanges = const <LvSelectorRange>[],
    this.selectorStrings = const <String>[],
    this.defaultFrame = 0,
    this.inPlacePairs = const <LvInPlaceArrayPair>[],
    this.inPlaceClusterPairs = const <LvInPlaceClusterPair>[],
  }) : displayedDisable = LvDisableFrame.ofLabel(displayedCase),
       displayedLabel = LvCaseLabel.ofLabel(displayedCase);

  @override
  final int oid;

  final LvStructureKind kind;

  final List<LvStructTerminal> terminals;

  final List<LvRegion> frames;

  final int displayedFrame;

  final String? displayedCase;

  final LvDisableFrame displayedDisable;

  final LvCaseLabel displayedLabel;

  final List<LvSelectorRange> selectorRanges;

  final List<String> selectorStrings;

  final int defaultFrame;

  final List<LvInPlaceArrayPair> inPlacePairs;

  final List<LvInPlaceClusterPair> inPlaceClusterPairs;

  @override
  List<int> get inputPorts => [
    for (final terminal in terminals)
      if (terminal.outerPort case final port? when terminal.outerIsSink) port,
  ];

  @override
  List<int> get outputPorts => [
    for (final terminal in terminals)
      if (terminal.outerPort case final port? when !terminal.outerIsSink) port,
  ];
}

class LvRegion {
  const LvRegion({required this.frameOid, required this.units, required this.edges});

  final int frameOid;

  final List<LvUnit> units;

  final List<LvEdge> edges;
}

class LvDataflow {
  const LvDataflow({
    required this.root,
    required this.edgeBySink,
    required this.edgeBySource,
    required this.ownerOfPort,
    required this.sinkPorts,
  });

  final LvRegion root;

  final Map<int, LvEdge> edgeBySink;

  final Map<int, LvEdge> edgeBySource;

  final Map<int, int> ownerOfPort;

  final Set<int> sinkPorts;

  LvEdge? into(int port) => edgeBySink[port];

  LvEdge? outOf(int port) => edgeBySource[port];
}

const Set<String> _viSuffixes = {'.vi', '.vim'};

bool _isViFileName(String name) => _viSuffixes.any(name.toLowerCase().endsWith);

/// Builds the dataflow of [unit]'s block diagram. With [resolve], a cluster wire no endpoint of
/// its own types takes its member shape from the connector-pane control of the callee it reaches.
({LvDataflow? dataflow, LvRefusal? refusal}) buildLvDataflow(
  LvViUnit unit, {
  LvDeclarations? declarations,
  LvViResolver? resolve,
  LvClassResolver? resolveClass,
}) {
  try {
    return (
      dataflow: _Builder(unit, declarations ?? LvDeclarations(), resolve, resolveClass).build(),
      refusal: null,
    );
  } on LvRefusedException catch (error) {
    return (dataflow: null, refusal: error.refusal);
  }
}

class _Builder {
  _Builder(this.unit, this.declarations, this.resolve, this.resolveClass);

  final LvViUnit unit;
  final LvDeclarations declarations;
  final LvViResolver? resolve;
  final LvClassResolver? resolveClass;

  RsrcDocument get doc => unit.doc;

  final Map<String, RsrcDocument?> _classData = {};

  RsrcDocument? _privateDataOf(List<String> qualifiedName) =>
      _classData.putIfAbsent(qualifiedName.join(':'), () => resolveClass?.call(qualifiedName));

  int _oid(int row) => doc.objects.oid(row);

  List<int> _terminals(int node) {
    final first = doc.nodes.terminalsFirst(node);
    return [for (var t = first; t < first + doc.nodes.terminalsCount(node); t++) t];
  }

  int _port(int terminal) => _oid(doc.terminals.object(terminal));

  String? _label(int row) {
    final span = doc.objects.label(row);
    final short = doc.objects.shortText(row);
    final text = (span.isEmpty && short != 0 ? lvUnpackShortText(short) : doc.text(span)).trim();
    return text.isEmpty ? null : text;
  }

  String? _typeName(int row) {
    final label = LvType.at(doc, doc.objects.type(row))?.label?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  String? _text(LwSpan span) => _text0(doc.text(span));

  String? _text0(String raw) {
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  int? _border(int terminal) {
    final border = doc.terminals.border(terminal);
    return border == lwNone ? null : border;
  }

  bool _isSinkTerminal(int terminal) => doc.terminals[terminal].direction == LwDirection.sink;

  late final Map<int, int> _terminalOfPort = {
    for (var t = 0; t < doc.terminals.length; t++) _port(t): t,
  };

  /// Each sub-VI call port by its oid: the call node and the pane index the port draws.
  late final Map<int, (int node, int pane)> _callPorts = {
    for (var node = 0; node < doc.nodes.length; node++)
      if (doc.nodes[node].kind == LwNodeKind.subVi)
        for (final (pane, terminal) in _terminals(node).indexed) _port(terminal): (node, pane),
  };

  final Map<int, LvViUnit?> _calleeOfNode = {};

  LvViUnit? _calleeOf(int node) => _calleeOfNode.putIfAbsent(node, () {
    final name = _label(doc.nodes.object(node));
    if (resolve == null || name == null || !_isViFileName(name)) return null;
    final link = _linkOf(node);
    if (link == null && doc.nodes.candidates(node) > 1) return null;
    return resolve!(LvCallee(caller: unit, fileName: name, link: link));
  });

  LvLink? _linkOf(int node) {
    final what = doc.nodes.what(node);
    if (what == lwNone) return null;
    final link = LvLink(doc, what);
    final name = _label(doc.nodes.object(node))?.toLowerCase();
    return link.qualifiedName.lastOrNull?.toLowerCase() == name ? link : null;
  }

  /// The cluster type the callee's connector-pane control gives [endpoint], a sub-VI call port.
  LvType? _paneCluster(int endpoint, {required bool array}) {
    final port = _callPorts[endpoint];
    if (port == null) return null;
    final (node, pane) = port;
    final callee = _calleeOf(node);
    if (callee == null || callee.paneWidth != doc.nodes.terminalsCount(node)) return null;
    if (callee.paneTerminal(pane) == null) return null;
    final type = callee.paneType(pane);
    final cluster = array ? type?.element : type;
    return cluster?.clusterBase == null ? null : cluster;
  }

  final edgeBySink = <int, LvEdge>{};
  final edgeBySource = <int, LvEdge>{};
  final ownerOfPort = <int, int>{};
  final sinkPorts = <int>{};

  LvDataflow build() {
    final root = _rootFrame();
    _buildEdges();
    return LvDataflow(
      root: _region(root, null),
      edgeBySink: edgeBySink,
      edgeBySource: edgeBySource,
      ownerOfPort: ownerOfPort,
      sinkPorts: sinkPorts,
    );
  }

  int _rootFrame() {
    final frames = doc.frames;
    for (var f = 0; f < frames.length; f++) {
      if (frames.structure(f) == lwNone) return _oid(frames.object(f));
    }
    lvRefuse(LvRefusalKind.noDiagram, 'the diagram has no top-level frame');
  }

  int? _structureFrame(int frame) => frame == lwNone || doc.frames.structure(frame) == lwNone ? null : frame;

  void _buildEdges() {
    final wires = doc.wires, ends = doc.wireEnds;
    for (var wire = 0; wire < wires.length; wire++) {
      final first = wires.endsFirst(wire), count = wires.endsCount(wire);
      for (var e = first; e < first + count; e++) {
        if (ends.object(e) == lwNone) {
          lvRefuse(
            LvRefusalKind.endpointBinding,
            'signal endpoint ${ends.oid(e)} resolves to no heap object',
            oid: ends.oid(e),
          );
        }
      }
      final signalOid = _oid(wires.object(wire));
      final source = wires.source(wire);
      if (source == lwNone) {
        lvRefuse(
          LvRefusalKind.wireDirection,
          'signal has no single source endpoint among $count; exactly one endpoint must read as a producer',
          oid: signalOid,
        );
      }
      final signal = lvSignalOf(doc, wire);
      if (signal == null) {
        lvRefuse(LvRefusalKind.wireType, 'signal carries no decoded type word', oid: signalOid);
      }
      final type = _wireType(wire, signal);
      if (!type.isMapped) {
        lvRefuse(LvRefusalKind.wireType, type.value.note ?? 'wire type is unmapped', oid: signalOid);
      }
      for (final declaration in lvDeclarationClosure(type.declarations)) {
        if (declaration.undeclarable case final why?) {
          lvRefuse(
            LvRefusalKind.typeDeclaration,
            'the wire\'s type spells ${declaration.name}, and $why',
            oid: signalOid,
          );
        }
      }
      final sourceOid = _oid(ends.object(source));
      final sinks = [
        for (var e = first; e < first + count; e++)
          if (e != source && _oid(ends.object(e)) != sourceOid) _oid(ends.object(e)),
      ];
      final edge = LvEdge(signalOid: signalOid, source: sourceOid, sinks: sinks, type: type);
      _edgeOfWire[wire] = edge;
      edgeBySource[edge.source] = edge;
      for (final sink in sinks) {
        edgeBySink[sink] = edge;
        sinkPorts.add(sink);
      }
    }
  }

  final Map<int, LvEdge> _edgeOfWire = {};

  LvWireType _wireType(int wire, LvSignal signal) {
    final direct = mapLvWireType(signal);
    if (direct.isMapped) return direct;
    final carried = LvType.at(doc, doc.wires.type(wire));
    if (kLvWireRefnumCodes.contains(signal.code)) {
      final contradicted = kLvRefnumContradictedCells.contains((signal.code, signal.depth));
      final dims = signal.arrayDims ?? (contradicted ? null : carried?.refnumDims);
      final array = (dims ?? 0) > 0;
      final qualifiedName = _classAt(carried, array: array);
      if (qualifiedName.isNotEmpty) {
        final classes = {
          for (final type in _endTypes(wire))
            if (_classAt(type, array: array) case final named when named.isNotEmpty) named.join(':'),
        };
        if (classes.length > 1) {
          lvRefuse(
            LvRefusalKind.wireType,
            'the wire\'s endpoints name ${classes.length} different classes, so the object it carries is not decided',
            oid: _oid(doc.wires.object(wire)),
          );
        }
        final element = lvClassObjectType(qualifiedName, _privateDataOf(qualifiedName), declarations);
        return lvClassObjectWireType(element, dims ?? 0);
      }
      return dims == null ? direct : lvRefnumWireType(signal, dims);
    }
    if (signal.code == LwTypeCode.untyped) {
      final reading = carried?.resolved;
      if (reading == null || _endsDisagree(wire)) return direct;
      final mapped = mapLvType(reading, 0, declarations);
      return mapped.isMapped ? LvWireType.scalarOf(mapped) : direct;
    }
    final array = (signal.arrayDims ?? 0) > 0;
    final level = array ? carried?.element : carried;
    if (signal.code == LwTypeCode.measureData) {
      return level?.resolved?.isTimestamp ?? false ? lvTimestampWireType(signal) : direct;
    }
    if (!kLvWireClusterCodes.contains(signal.code)) return direct;
    final readings = level?.clusterBase != null
        ? [
            for (final type in _endTypes(wire))
              if (array ? type.element : type case final cluster? when cluster.clusterBase != null)
                lvClusterWireType(signal, cluster, declarations),
          ]
        : [
            for (final endpoint in _endpoints(wire))
              if (_paneCluster(_oid(endpoint), array: array) case final cluster?)
                lvClusterWireType(signal, cluster, declarations),
          ];
    if (readings.isEmpty) return direct;
    final types = {for (final reading in readings) reading.dartType};
    if (types.length != 1) {
      lvRefuse(
        LvRefusalKind.wireType,
        'the wire\'s endpoints resolve ${types.length} different Dart types, '
        'so the value it carries is not decided',
        oid: _oid(doc.wires.object(wire)),
      );
    }
    return readings.first;
  }

  bool _endsDisagree(int wire) => doc.wires[wire].known.has(LwWireKnown.endsDisagree);

  List<String> _classAt(LvType? type, {required bool array}) =>
      (array ? type?.element ?? type : type)?.resolved?.className ?? const [];

  List<LvType> _endTypes(int wire) {
    final wires = doc.wires, ends = doc.wireEnds;
    final first = wires.endsFirst(wire);
    return [
      for (var e = first; e < first + wires.endsCount(wire); e++)
        if (LvType.at(doc, ends.type(e)) case final type?) type,
    ];
  }

  List<int> _endpoints(int wire) {
    final wires = doc.wires, ends = doc.wireEnds;
    final first = wires.endsFirst(wire);
    return [
      for (var e = first; e < first + wires.endsCount(wire); e++)
        if (ends.object(e) != lwNone) ends.object(e),
    ];
  }

  late final Map<int?, List<int>> _nodesByFrame = () {
    final byFrame = <int?, List<int>>{};
    for (var node = 0; node < doc.nodes.length; node++) {
      if (doc.nodes.inside(node) != lwNone) continue;
      byFrame.putIfAbsent(_structureFrame(doc.nodes.frame(node)), () => []).add(node);
    }
    return byFrame;
  }();

  late final Map<int?, List<int>> _wiresByFrame = () {
    final byFrame = <int?, List<int>>{};
    for (var wire = 0; wire < doc.wires.length; wire++) {
      if (doc.wires.inside(wire) != lwNone) continue;
      byFrame.putIfAbsent(_structureFrame(doc.wires.frame(wire)), () => []).add(wire);
    }
    return byFrame;
  }();

  LvRegion _region(int frameOid, int? frame) {
    final units = <LvUnit>[];
    for (final node in _nodesByFrame[frame] ?? const <int>[]) {
      switch (doc.nodes[node].kind) {
        case LwNodeKind.structure:
          units.add(_structUnit(node));
        case LwNodeKind.subVi:
          units.add(_subViUnit(node));
        case LwNodeKind.constant:
          if (_constUnit(node) case final constant?) units.add(constant);
        case LwNodeKind.panelTerminal:
          units.add(_interfaceUnit(node));
        case LwNodeKind.primitive || LwNodeKind.other || LwNodeKind.foreignCall || LwNodeKind.xnode:
          units.add(_primUnit(node));
        case LwNodeKind.border:
      }
    }
    final edges = [
      for (final wire in _wiresByFrame[frame] ?? const <int>[])
        if (_edgeOfWire[wire] case final edge?) edge,
    ];
    return LvRegion(frameOid: frameOid, units: units, edges: edges);
  }

  List<int> _anchorsOf(int border, int structureNode) {
    final outers = [
      for (final terminal in _terminals(structureNode))
        if (doc.terminals[terminal].role case LwTerminalRole.inPlaceArray || LwTerminalRole.inPlaceIndex) terminal,
    ];
    return [
      for (final terminal in _terminals(border))
        if (_border(terminal) case final record?)
          for (final outer in outers)
            if (_border(outer) == record) outer,
    ];
  }

  LvConstUnit? _constUnit(int node) {
    final terminals = _terminals(node);
    if (terminals.length != 1) return null;
    final object = doc.nodes.object(node);
    final port = _port(terminals.single);
    ownerOfPort[port] = _oid(object);
    final what = doc.nodes.what(node);
    final short = what == lwNone ? 0 : doc.constants.labelShort(what);
    return LvConstUnit(
      oid: _oid(object),
      port: port,
      constant: what == lwNone ? null : LvConstant(doc, what),
      label:
          (what == lwNone ? null : _text(doc.constants.label(what))) ??
          (short == 0 ? null : _text0(lvUnpackShortText(short))),
    );
  }

  LvInterfaceUnit _interfaceUnit(int node) {
    final object = doc.nodes.object(node);
    final oid = _oid(object);
    ownerOfPort[oid] = oid;
    final terminal = _terminals(node).firstOrNull;
    final objects = doc.objects;
    return LvInterfaceUnit(
      oid: oid,
      name: _typeName(object),
      isIndicator: terminal != null && _isSinkTerminal(terminal),
      bounds: objects.hasBounds(object) == 0 ? null : (left: objects.left(object), top: objects.top(object)),
    );
  }

  LvSubViUnit _subViUnit(int node) {
    final object = doc.nodes.object(node);
    final ports = <int>[];
    final inputs = <int>[], outputs = <int>[];
    for (final terminal in _terminals(node)) {
      final port = _port(terminal);
      ownerOfPort[port] = _oid(object);
      ports.add(port);
      (_isSinkTerminal(terminal) ? inputs : outputs).add(port);
    }
    final name = _label(object);
    return LvSubViUnit(
      oid: _oid(object),
      classCode: doc.objects.classCode(object),
      calleeName: name != null && _isViFileName(name) ? name : null,
      link: _linkOf(node),
      linkCandidates: doc.nodes.candidates(node),
      panePorts: ports,
      inputPorts: inputs,
      outputPorts: outputs,
    );
  }

  LvPrimUnit _primUnit(int node) {
    final object = doc.nodes.object(node);
    final inputs = <int>[], outputs = <int>[];
    final roleFlags = <int, int>{};
    final drawnTop = <int, int>{};
    final memberName = <int, String>{};
    for (final terminal in _terminals(node)) {
      final port = _port(terminal);
      ownerOfPort[port] = _oid(object);
      (_isSinkTerminal(terminal) ? inputs : outputs).add(port);
      roleFlags[port] = doc.terminals.partFlags(terminal);
      if (_text(doc.terminals.name(terminal)) case final name?) memberName[port] = name;
      if (doc.terminals[terminal].flags.has(LwTerminalFlags.hasAttach)) {
        drawnTop[port] = doc.terminals.attachY(terminal);
      }
    }
    final what = doc.nodes.what(node);
    final primResId = doc.nodes[node].kind == LwNodeKind.primitive && what != lwNone ? what : null;
    return LvPrimUnit(
      oid: _oid(object),
      classCode: doc.objects.classCode(object),
      op: primResId == null ? null : PrimOp.of(primResId),
      primResId: primResId,
      label: _label(object),
      inputPorts: inputs,
      outputPorts: outputs,
      portRoleFlags: roleFlags,
      portDrawnTop: drawnTop,
      nodeFlags: doc.objects.flags(object),
      portMemberName: memberName,
    );
  }

  static const Map<LwStructureKind, LvStructureKind> _kinds = {
    LwStructureKind.structureFor: LvStructureKind.forLoop,
    LwStructureKind.structureWhile: LvStructureKind.whileLoop,
    LwStructureKind.structureCase: LvStructureKind.caseStructure,
    LwStructureKind.structureDisable: LvStructureKind.disableStructure,
    LwStructureKind.structureFlatSequence: LvStructureKind.flatSequence,
    LwStructureKind.structureInPlace: LvStructureKind.inPlaceElement,
  };

  static LvTerminalRole? _roleOf(LwTerminalRole role, LvStructureKind kind) => switch (role) {
    LwTerminalRole.tunnel => switch (kind) {
      LvStructureKind.forLoop || LvStructureKind.whileLoop => LvTerminalRole.loopTunnel,
      LvStructureKind.caseStructure => LvTerminalRole.caseTunnel,
      LvStructureKind.disableStructure => LvTerminalRole.disableTunnel,
      LvStructureKind.inPlaceElement => LvTerminalRole.inPlaceTunnel,
      LvStructureKind.flatSequence => null,
    },
    LwTerminalRole.shiftLeft => LvTerminalRole.leftShiftRegister,
    LwTerminalRole.shiftRight => LvTerminalRole.rightShiftRegister,
    LwTerminalRole.iteration => LvTerminalRole.iteration,
    LwTerminalRole.count => LvTerminalRole.count,
    LwTerminalRole.loopCondition => LvTerminalRole.conditional,
    LwTerminalRole.tunnelCondition => LvTerminalRole.tunnelCondition,
    LwTerminalRole.selector => LvTerminalRole.selector,
    LwTerminalRole.sequenceTunnel => LvTerminalRole.sequenceTunnel,
    LwTerminalRole.frameTunnel => LvTerminalRole.sequenceBorder,
    LwTerminalRole.plain ||
    LwTerminalRole.inPlaceArray ||
    LwTerminalRole.inPlaceIndex ||
    LwTerminalRole.inPlaceElement => null,
  };

  LvStructUnit _structUnit(int node) {
    final object = doc.nodes.object(node);
    final row = doc.nodes.what(node);
    final kind = _kinds[doc.structures[row].kind];
    if (kind == null) {
      final code = doc.objects.classCode(object);
      lvRefuse(
        LvRefusalKind.structure,
        'structure class 0x${code.toRadixString(16)} '
        '(${LwDiagramClass.of(code)?.row.name ?? 'unknown'}) has no modelled control flow',
        oid: _oid(object),
      );
    }
    final structures = doc.structures, frames = doc.frames;
    final frameRows = [
      for (var f = structures.framesFirst(row); f < structures.framesFirst(row) + structures.framesCount(row); f++) f,
    ];
    final innerFrame = <int, int>{};
    for (final terminal in _terminals(node)) {
      final frame = doc.terminals.frame(terminal);
      if (frame != lwNone && frames.structure(frame) == row) innerFrame[terminal] = frame;
    }
    final groups = <int, List<int>>{};
    final groupOf = <int, int>{};
    for (final terminal in _terminals(node)) {
      final role = doc.terminals[terminal].role;
      if (role == LwTerminalRole.plain || role == LwTerminalRole.inPlaceArray || role == LwTerminalRole.inPlaceIndex) {
        continue;
      }
      final record = _border(terminal) ?? doc.terminals.object(terminal);
      groups.putIfAbsent(record, () => []).add(terminal);
      groupOf[terminal] = record;
    }
    final terminals = <LvStructTerminal>[];
    for (final MapEntry(key: record, value: members) in groups.entries) {
      final first = doc.terminals[members.first];
      final role = _roleOf(first.role, kind);
      if (role == null) continue;
      int? outer;
      final inner = <int, int>{};
      for (final terminal in members) {
        final port = _port(terminal);
        ownerOfPort[port] = _oid(object);
        if (innerFrame[terminal] case final frame?) {
          inner[_oid(frames.object(frame))] = port;
        } else {
          outer = port;
        }
      }
      int? partner;
      if (role == LvTerminalRole.leftShiftRegister ||
          role == LvTerminalRole.rightShiftRegister ||
          role == LvTerminalRole.tunnelCondition) {
        for (final terminal in members) {
          final pair = doc.terminals.pair(terminal);
          if (pair == lwNone) continue;
          partner = _oid(groupOf[pair] ?? _border(pair) ?? doc.terminals.object(pair));
          break;
        }
      }
      final outerTerminal = outer == null ? null : _terminalOfPort[outer];
      terminals.add(
        LvStructTerminal(
          oid: _oid(record),
          role: role,
          outerPort: outer,
          innerPorts: inner,
          autoIndexing: first.flags.has(LwTerminalFlags.autoIndex),
          partnerOid: partner,
          outerIsSink: outerTerminal != null && _isSinkTerminal(outerTerminal),
          polarity: role == LvTerminalRole.conditional
              ? (first.flags.has(LwTerminalFlags.inverted)
                    ? LvConditionalPolarity.continueIfTrue
                    : LvConditionalPolarity.stopIfTrue)
              : null,
        ),
      );
    }
    var pairs = const <LvInPlaceArrayPair>[];
    var clusterPairs = const <LvInPlaceClusterPair>[];
    if (kind == LvStructureKind.inPlaceElement) {
      final inPlace = _inPlacePairs(node, object, frameRows.length == 1 ? frameRows.single : null);
      terminals.addAll(inPlace.terminals);
      pairs = inPlace.pairs;
      clusterPairs = inPlace.clusterPairs;
    }
    final shown = structures.shown(row);
    final defaultFrame = structures.defaultFrame(row);
    final stored = [
      for (final frame in frameRows)
        for (var r = frames.rangesFirst(frame); r < frames.rangesFirst(frame) + frames.rangesCount(frame); r++)
          (range: r, frame: frames.index(frame)),
    ]..sort((a, b) => doc.caseRanges.order(a.range).compareTo(doc.caseRanges.order(b.range)));
    final ranges = <LvSelectorRange>[];
    final strings = <String>[];
    for (final (:range, :frame) in stored) {
      ranges.add(_range(range, frame, strings));
    }
    final selectorShort = structures.labelShort(row);
    return LvStructUnit(
      oid: _oid(object),
      kind: kind,
      terminals: terminals,
      inPlacePairs: pairs,
      inPlaceClusterPairs: clusterPairs,
      frames: [for (final frame in frameRows) _region(_oid(frames.object(frame)), frame)],
      displayedFrame: shown == lwNone ? frameRows.length : frames.index(shown),
      displayedCase:
          _text(structures.label(row)) ?? (selectorShort == 0 ? null : _text0(lvUnpackShortText(selectorShort))),
      selectorRanges: ranges,
      selectorStrings: strings,
      defaultFrame: defaultFrame == lwNone ? 0 : frames.index(defaultFrame),
    );
  }

  static const Map<LwBound, LvSelectorBound> _bounds = {
    LwBound.single: LvSelectorBound.single,
    LwBound.inclusive: LvSelectorBound.inclusive,
    LwBound.open: LvSelectorBound.unbounded,
  };

  LvSelectorRange _range(int r, int frame, List<String> strings) {
    final ranges = doc.caseRanges;
    final range = ranges[r];
    var low = ranges.low(r);
    var high = range.textForm == LwCaseText.number ? ranges.high(r) : null;
    switch (range.textForm) {
      case LwCaseText.text:
        low = strings.length;
        strings.add(doc.text(ranges.text(r)));
        if (!ranges.highText(r).isEmpty) {
          high = strings.length;
          strings.add(doc.text(ranges.highText(r)));
        }
      case LwCaseText.packedText:
        low = strings.length;
        strings.add(lvUnpackShortText(ranges.low(r)));
      case LwCaseText.number:
    }
    return LvSelectorRange(
      low: low,
      high: high ?? low,
      lowBound: _bounds[range.lowBound],
      highBound: _bounds[range.highBound],
      frame: frame,
    );
  }

  /// An In Place Element structure's Index/Replace Array Elements and Unbundle/Bundle Cluster
  /// Elements pairs.
  ({List<LvStructTerminal> terminals, List<LvInPlaceArrayPair> pairs, List<LvInPlaceClusterPair> clusterPairs})
  _inPlacePairs(int node, int structure, int? frame) {
    final borders = [
      for (final border in _nodesByFrame[frame] ?? const <int>[])
        if (doc.nodes[border].kind == LwNodeKind.border) border,
    ];
    final modelled =
        borders.isNotEmpty && borders.every((border) => doc.nodes.variant(border) != LwBorderKind.other.value);
    if (frame == null || !modelled) {
      lvRefuse(
        LvRefusalKind.structure,
        'an In Place Element structure whose border nodes are '
        '${borders.map((border) => '0x${doc.objects.classCode(doc.nodes.object(border)).toRadixString(16)}').join(', ')} '
        'has no modelled control flow; only Index/Replace Array Elements and Unbundle/Bundle Cluster Elements do',
        oid: _oid(structure),
      );
    }
    final frameOid = _oid(doc.frames.object(frame));
    final terminals = <LvStructTerminal>[];
    final sides = <bool, List<({int anchor, List<int> indices, List<String> names, List<int> elements, bool left})>>{};
    for (final border in borders) {
      final anchors = _anchorsOf(border, node);
      int? anchor;
      var left = false;
      final indices = <int>[], names = <String>[], elements = <int>[];
      for (final outer in anchors) {
        final port = _port(outer);
        ownerOfPort[port] = _oid(structure);
        final isArray = doc.terminals[outer].role == LwTerminalRole.inPlaceArray;
        if (isArray) {
          anchor = port;
          left = _isSinkTerminal(outer);
        } else {
          indices.add(port);
        }
        terminals.add(
          LvStructTerminal(
            oid: _oid(_border(outer) ?? doc.terminals.object(outer)),
            role: isArray ? LvTerminalRole.inPlaceArray : LvTerminalRole.inPlaceIndex,
            outerPort: port,
            innerPorts: const {},
            autoIndexing: false,
            partnerOid: null,
            outerIsSink: _isSinkTerminal(outer),
          ),
        );
      }
      final cluster = indices.isEmpty;
      for (final terminal in _terminals(border)) {
        if (doc.terminals[terminal].role != LwTerminalRole.inPlaceElement) continue;
        final holder = doc.terminals.object(terminal);
        final port = _port(terminal);
        ownerOfPort[port] = _oid(structure);
        elements.add(port);
        if (cluster) {
          final name = _text(doc.terminals.name(terminal));
          if (name == null) {
            lvRefuse(
              LvRefusalKind.structure,
              'an Unbundle/Bundle Cluster Elements terminal names no member',
              oid: _oid(structure),
            );
          }
          names.add(name);
        }
        terminals.add(
          LvStructTerminal(
            oid: _oid(_border(terminal) ?? holder),
            role: LvTerminalRole.inPlaceElement,
            outerPort: null,
            innerPorts: {frameOid: port},
            autoIndexing: false,
            partnerOid: null,
            outerIsSink: false,
          ),
        );
      }
      if (anchor == null || (!cluster && indices.length != elements.length)) {
        lvRefuse(
          LvRefusalKind.structure,
          'an In Place Element border node draws ${indices.length} indices for ${elements.length} elements',
          oid: _oid(doc.nodes.object(border)),
        );
      }
      sides.putIfAbsent(cluster, () => []).add((
        anchor: anchor,
        indices: indices,
        names: names,
        elements: elements,
        left: left,
      ));
    }
    final pairs = <LvInPlaceArrayPair>[];
    final clusterPairs = <LvInPlaceClusterPair>[];
    for (final MapEntry(key: cluster, value: nodes) in sides.entries) {
      final lefts = nodes.where((node) => node.left).toList(), rights = nodes.where((node) => !node.left).toList();
      if (lefts.length != rights.length) {
        lvRefuse(
          LvRefusalKind.structure,
          'an In Place Element structure draws ${lefts.length} left and ${rights.length} right border nodes',
          oid: _oid(structure),
        );
      }
      for (var i = 0; i < lefts.length; i++) {
        final left = lefts[i], right = rights[i];
        if (left.elements.length != right.elements.length) {
          lvRefuse(LvRefusalKind.structure, 'an In Place Element pair is uneven', oid: _oid(structure));
        }
        if (!cluster) {
          pairs.add(
            LvInPlaceArrayPair(
              arrayIn: left.anchor,
              arrayOut: right.anchor,
              elements: [
                for (var k = 0; k < left.elements.length; k++)
                  (
                    indexIn: left.indices[k],
                    indexOut: right.indices[k],
                    elementOut: left.elements[k],
                    elementIn: right.elements[k],
                  ),
              ],
            ),
          );
        } else {
          for (var k = 0; k < left.elements.length; k++) {
            if (left.names[k] != right.names[k]) {
              lvRefuse(
                LvRefusalKind.structure,
                'an Unbundle/Bundle Cluster Elements pair names different members',
                oid: _oid(structure),
              );
            }
          }
          clusterPairs.add(
            LvInPlaceClusterPair(
              clusterIn: left.anchor,
              clusterOut: right.anchor,
              members: [
                for (var k = 0; k < left.elements.length; k++)
                  (name: left.names[k], elementOut: left.elements[k], elementIn: right.elements[k]),
              ],
            ),
          );
        }
      }
    }
    if (pairs.isEmpty && clusterPairs.isEmpty) {
      lvRefuse(
        LvRefusalKind.structure,
        'an In Place Element structure draws no border-node pair',
        oid: _oid(structure),
      );
    }
    return (terminals: terminals, pairs: pairs, clusterPairs: clusterPairs);
  }
}
