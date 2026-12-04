import 'dart:convert';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'declare.dart';
import 'library_gaps.dart';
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
  final entry = symbol.isEmpty ? null : doc.text(symbol, encoding: latin1);
  final library = lvPathBodyText(doc.bytes(doc.nodes.path(node)));
  return 'the diagram calls ${entry == null ? 'an entry point' : '`$entry`'} in '
      '${library == null ? 'a native shared library the node names no path for' : '`$library`'}, '
      'whose behaviour is not in the VI';
}

class LvSubViUnit extends LvUnit {
  const LvSubViUnit({
    required this.oid,
    required this.classCode,
    required this.calleeName,
    required this.panePorts,
    required this.inputPorts,
    required this.outputPorts,
  });

  @override
  final int oid;

  final int classCode;

  final String? calleeName;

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
        text = doc.text(constants.text(row), encoding: latin1);
      case LwConstantKind.array:
        final first = constants.elementsFirst(row), count = constants.elementsCount(row);
        final kinds = {for (var e = first; e < first + count; e++) constants[e].kind};
        final dims = [
          for (var d = 0; d < constants.dimsCount(row); d++) doc.derivedWords.value(constants.dimsFirst(row) + d),
        ];
        if (count == 0) {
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
          textArray = [for (var e = first; e < first + count; e++) doc.text(constants.text(e), encoding: latin1)];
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
  LvGaps get gaps => unit.gaps;

  final Map<String, RsrcDocument?> _classData = {};

  RsrcDocument? _privateDataOf(List<String> qualifiedName) =>
      _classData.putIfAbsent(qualifiedName.join(':'), () => resolveClass?.call(qualifiedName));

  int _oid(int row) => doc.objects.oid(row);

  List<int> _terminals(int node) {
    final first = doc.nodes.terminalsFirst(node);
    return [for (var t = first; t < first + doc.nodes.terminalsCount(node); t++) t];
  }

  int _port(int terminal) => _oid(doc.terminals.object(terminal));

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
    final name = gaps.label(doc.nodes.object(node));
    if (resolve == null || name == null || !_isViFileName(name)) return null;
    final link = unit.linkTo(name);
    if (link == null && unit.links.any((l) => l.qualifiedName.lastOrNull?.toLowerCase() == name.toLowerCase())) {
      return null;
    }
    return resolve!(LvCallee(caller: unit, fileName: name, link: link));
  });

  /// The cluster type the callee's connector-pane control gives [endpoint], a sub-VI call port.
  LvType? _paneCluster(int endpoint, {required bool array}) {
    final port = _callPorts[endpoint];
    if (port == null) return null;
    final (node, pane) = port;
    final callee = _calleeOf(node);
    if (callee == null || callee.paneWidth != doc.nodes.terminalsCount(node)) return null;
    final terminal = callee.paneTerminal(pane);
    if (terminal == null) return null;
    final row = callee.gaps.rowOf(terminal);
    return row == null ? null : callee.gaps.clusterOfEndpoint(row, array: array);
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
    final objects = doc.objects;
    for (var row = 0; row < objects.length; row++) {
      if (objects.heap(row) != LwHeapKind.diagram.value || objects.parent(row) != lwNone) continue;
      for (final child in gaps.children(row)) {
        if (objects[child].role == LwClassRole.frame) return objects.oid(child);
      }
    }
    lvRefuse(LvRefusalKind.noDiagram, 'the diagram has no top-level frame');
  }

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
    final endpoints = gaps.endpoints(wire);
    if (kLvWireRefnumCodes.contains(signal.typeCode)) {
      final dims = gaps.refnumWireDims(wire, signal, kLvWireRefnumCodes) ?? signal.arrayDims;
      final classes = <String>{};
      List<String>? qualifiedName;
      for (final endpoint in endpoints) {
        if (gaps.classOfEndpoint(endpoint, array: (dims ?? 0) > 0) case final named?) {
          qualifiedName = named;
          classes.add(named.join(':'));
        }
      }
      if (qualifiedName != null) {
        if (classes.length != 1) {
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
    if (signal.typeCode == kLvUntypedSignalCode) {
      final reading = gaps.scalarOfEndpoints(wire);
      if (reading == null) return direct;
      final mapped = mapLvType(reading, 0, declarations);
      return mapped.isMapped ? LvWireType.scalarOf(mapped) : direct;
    }
    if (signal.typeCode == LwTypeCodes.measureData) {
      final array = (signal.arrayDims ?? 0) > 0;
      if (endpoints.any((endpoint) => gaps.endpointIsTimestamp(endpoint, array: array))) {
        return lvTimestampWireType(signal);
      }
      return direct;
    }
    if (!kLvWireClusterCodes.contains(signal.typeCode)) return direct;
    final array = (signal.arrayDims ?? 0) > 0;
    final readings = <LvWireType>[
      for (final endpoint in endpoints)
        if (gaps.clusterOfEndpoint(endpoint, array: array) case final cluster?)
          lvClusterWireType(signal, cluster, declarations),
    ];
    if (readings.isEmpty) {
      for (final endpoint in endpoints) {
        if (_paneCluster(_oid(endpoint), array: array) case final cluster?) {
          readings.add(lvClusterWireType(signal, cluster, declarations));
        }
      }
    }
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

  late final Map<int?, List<int>> _nodesByFrame = () {
    final byFrame = <int?, List<int>>{};
    for (var node = 0; node < doc.nodes.length; node++) {
      if (!gaps.onDiagram(doc.nodes.object(node))) continue;
      final frame = doc.nodes.frame(node);
      byFrame.putIfAbsent(frame == lwNone ? null : frame, () => []).add(node);
    }
    return byFrame;
  }();

  late final Map<int?, List<int>> _wiresByFrame = () {
    final byFrame = <int?, List<int>>{};
    for (var wire = 0; wire < doc.wires.length; wire++) {
      if (!gaps.onDiagram(doc.wires.object(wire))) continue;
      byFrame.putIfAbsent(gaps.frameOfWire(wire), () => []).add(wire);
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
        case LwNodeKind.primitive || LwNodeKind.other || LwNodeKind.foreignCall:
          if (!_isInPlaceBorderNode(node)) units.add(_primUnit(node));
      }
    }
    final edges = [
      for (final wire in _wiresByFrame[frame] ?? const <int>[])
        if (_edgeOfWire[wire] case final edge?) edge,
    ];
    return LvRegion(frameOid: frameOid, units: units, edges: edges);
  }

  bool _isInPlaceBorderNode(int node) =>
      doc.nodes[node].kind == LwNodeKind.other &&
          _terminals(node).any((terminal) => doc.terminals[terminal].role == LwTerminalRole.inPlaceElement) ||
      _borderAnchors.containsKey(node);

  late final Map<int, List<int>> _borderAnchors = () {
    final anchors = <int, List<int>>{};
    for (var node = 0; node < doc.nodes.length; node++) {
      if (doc.nodes[node].kind != LwNodeKind.other) continue;
      for (final terminal in _terminals(node)) {
        final record = gaps.firstChild(doc.terminals.object(terminal));
        if (record == null) continue;
        for (final target in gaps.referenced(record)) {
          final outer = _terminalOfRow[target];
          if (outer == null) continue;
          final role = doc.terminals[outer].role;
          if (role == LwTerminalRole.inPlaceArray || role == LwTerminalRole.inPlaceIndex) {
            anchors.putIfAbsent(node, () => []).add(outer);
          }
        }
      }
    }
    return anchors;
  }();

  late final Map<int, int> _terminalOfRow = {
    for (var t = 0; t < doc.terminals.length; t++) doc.terminals.object(t): t,
  };

  LvConstUnit? _constUnit(int node) {
    final terminals = _terminals(node);
    if (terminals.length != 1) return null;
    final object = doc.nodes.object(node);
    final port = _port(terminals.single);
    ownerOfPort[port] = _oid(object);
    final what = doc.nodes.what(node);
    return LvConstUnit(
      oid: _oid(object),
      port: port,
      constant: what == lwNone ? null : LvConstant(doc, what),
      label: gaps.constantLabel(object),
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
      name: gaps.typeName(object),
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
    final name = gaps.label(object);
    return LvSubViUnit(
      oid: _oid(object),
      classCode: doc.objects.classCode(object),
      calleeName: name != null && _isViFileName(name) ? name : null,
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
      final holder = doc.terminals.object(terminal);
      ownerOfPort[port] = _oid(object);
      (_isSinkTerminal(terminal) ? inputs : outputs).add(port);
      roleFlags[port] = gaps.portRoleFlags(holder);
      if (gaps.portMemberName(holder) case final name?) memberName[port] = name;
      if (doc.terminals[terminal].flags.has(LwTerminalFlags.hasAttach)) {
        drawnTop[port] = doc.terminals.attachY(terminal);
      }
    }
    final what = doc.nodes.what(node);
    final primResId = doc.nodes[node].kind == LwNodeKind.primitive && what != lwNone ? what : null;
    return LvPrimUnit(
      oid: _oid(object),
      classCode: doc.objects.classCode(object),
      op: primResId == null ? null : PrimOp.fromId(primResId),
      primResId: primResId,
      label: gaps.label(object),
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
    _ => null,
  };

  LvStructUnit _structUnit(int node) {
    final object = doc.nodes.object(node);
    final row = doc.nodes.what(node);
    final kind = _kinds[doc.structures[row].kind];
    if (kind == null) {
      final code = doc.objects.classCode(object);
      final known = LwCatalogue.find(LwTable.classes, code);
      lvRefuse(
        LvRefusalKind.structure,
        'structure class 0x${code.toRadixString(16)} '
        '(${known == null ? 'unknown' : LwCatalogue.classes.name(known)}) has no modelled control flow',
        oid: _oid(object),
      );
    }
    final structures = doc.structures, frames = doc.frames;
    final frameRows = [
      for (var f = structures.framesFirst(row); f < structures.framesFirst(row) + structures.framesCount(row); f++) f,
    ];
    final innerFrame = <int, int>{};
    for (final terminal in _terminals(node)) {
      final frame = gaps.frameOf(doc.terminals.object(terminal));
      if (frame != null && frames.structure(frame) == row) innerFrame[terminal] = frame;
    }
    final groups = <int, List<int>>{};
    final groupOf = <int, int>{};
    for (final terminal in _terminals(node)) {
      final role = doc.terminals[terminal].role;
      if (role == LwTerminalRole.plain || role == LwTerminalRole.inPlaceArray || role == LwTerminalRole.inPlaceIndex) {
        continue;
      }
      final holder = doc.terminals.object(terminal);
      final record = gaps.recordOfHolder(holder) ?? holder;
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
          partner = _oid(
            groupOf[pair] ?? gaps.recordOfHolder(doc.terminals.object(pair)) ?? doc.terminals.object(pair),
          );
          break;
        }
        if (partner == null && role != LvTerminalRole.tunnelCondition) {
          for (final target in gaps.referenced(record)) {
            if (target != record && groups.containsKey(target)) {
              partner = _oid(target);
              break;
            }
          }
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
    final ranges = <LvSelectorRange>[];
    final strings = <String>[];
    for (final frame in frameRows) {
      final first = frames.rangesFirst(frame);
      for (var r = first; r < first + frames.rangesCount(frame); r++) {
        ranges.add(_range(r, frames.index(frame), strings));
      }
    }
    return LvStructUnit(
      oid: _oid(object),
      kind: kind,
      terminals: terminals,
      inPlacePairs: pairs,
      inPlaceClusterPairs: clusterPairs,
      frames: [for (final frame in frameRows) _region(_oid(frames.object(frame)), frame)],
      displayedFrame: shown == lwNone ? frameRows.length : frames.index(shown),
      displayedCase: gaps.displayedCase(object),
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
    switch (range.textForm) {
      case LwCaseText.text:
        low = strings.length;
        strings.add(doc.text(ranges.text(r), encoding: latin1));
      case LwCaseText.packedText:
        low = strings.length;
        strings.add(lvUnpackShortText(ranges.low(r)));
      case LwCaseText.number:
    }
    return LvSelectorRange(
      low: low,
      high: range.textForm == LwCaseText.number ? ranges.high(r) : low,
      lowBound: _bounds[range.lowBound],
      highBound: _bounds[range.highBound],
      frame: frame,
    );
  }

  /// An In Place Element structure's Index/Replace Array Elements and Unbundle/Bundle Cluster
  /// Elements pairs.
  ({List<LvStructTerminal> terminals, List<LvInPlaceArrayPair> pairs, List<LvInPlaceClusterPair> clusterPairs})
  _inPlacePairs(int node, int structure, int? frame) {
    final markers = gaps.inPlacePairs(structure);
    if (frame == null || !markers.modelled) {
      lvRefuse(
        LvRefusalKind.structure,
        'an In Place Element structure whose border-node pairs are '
        '${markers.classes.map((code) => '0x${code.toRadixString(16)}').join(', ')} has no modelled control '
        'flow; only Index/Replace Array Elements and Unbundle/Bundle Cluster Elements do',
        oid: _oid(structure),
      );
    }
    final frameOid = _oid(doc.frames.object(frame));
    final terminals = <LvStructTerminal>[];
    final sides = <bool, List<({int anchor, List<int> indices, List<String> names, List<int> elements, bool left})>>{};
    for (final border in _nodesByFrame[frame] ?? const <int>[]) {
      if (!_isInPlaceBorderNode(border)) continue;
      final anchors = _borderAnchors[border] ?? const <int>[];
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
            oid: _oid(gaps.recordOfHolder(doc.terminals.object(outer)) ?? doc.terminals.object(outer)),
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
          final name = gaps.portMemberName(holder);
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
            oid: _oid(gaps.firstChild(holder) ?? holder),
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
