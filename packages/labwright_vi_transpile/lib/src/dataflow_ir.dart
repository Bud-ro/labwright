import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'declare.dart';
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

  /// An In Place Element border node's value terminal: its outer side is the structure's
  /// holder of the cluster, its inner side is unwired.
  inPlaceArray,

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

  variable,

  viServerReference,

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
    required this.compoundOperation,
    required this.unbundles,
    required this.invertedPorts,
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

  final LwCompoundArithmeticOperation? compoundOperation;

  final bool? unbundles;

  final Set<int> invertedPorts;

  final Map<int, String> portMemberName;
}

String lvForeignCallDetail(LwObject node) {
  final symbol = node.callLibrary!.nodeName;
  final entry = symbol.isEmpty ? null : symbol;
  final library = lvForeignCallLibrary(node);
  return 'the diagram calls ${entry == null ? 'an entry point' : '`$entry`'} in '
      '${library == null ? 'a native shared library the node names no path for' : '`$library`'}, '
      'whose behavior is not in the VI';
}

String? lvForeignCallLibrary(LwObject node) {
  final parts = node.callLibrary!.library.components;
  return parts.isEmpty ? null : parts.join(r'\');
}

class LvSubViUnit extends LvUnit {
  const LvSubViUnit({
    required this.oid,
    required this.classCode,
    required this.calleeName,
    required this.link,
    required this.panePorts,
    required this.inputPorts,
    required this.outputPorts,
  });

  @override
  final int oid;

  final int classCode;

  final String? calleeName;

  final LwLink? link;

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
  LvConstant(LwData value, LwType? type) {
    switch (value.kind) {
      case LwDataKind.integer:
        numeric = value.integer;
      case LwDataKind.single:
        numeric = value.single;
      case LwDataKind.double$:
        numeric = value.double$;
      case LwDataKind.boolean:
        boolValue = value.boolean;
      case LwDataKind.text:
        text = value.text;
      case LwDataKind.array:
        final elements = value.array!;
        final dims = arrayDims = elements.dimensions.toList();
        final count = dims.fold(1, (count, size) => count * size);
        final element = type?.resolved.array?.element.resolved;
        if (count == 0) {
          array = const [];
          textArray = const [];
        } else if (elements.elements.isEmpty) {
          if (element != null) array = _numbers(elements.numbers, element.code, count);
        } else if (elements.elements.every((item) => item.kind == LwDataKind.text)) {
          textArray = [for (final item in elements.elements) item.text!];
        }
      case _:
    }
  }

  static List<num>? _numbers(Uint8List bytes, LwTypeCode code, int count) {
    final data = ByteData.sublistView(bytes);
    final num Function(int)? at = switch (code) {
      LwTypeCode.i8 => data.getInt8,
      LwTypeCode.u8 || LwTypeCode.enumU8 => data.getUint8,
      LwTypeCode.i16 => (offset) => data.getInt16(offset, Endian.host),
      LwTypeCode.u16 || LwTypeCode.enumU16 => (offset) => data.getUint16(offset, Endian.host),
      LwTypeCode.i32 => (offset) => data.getInt32(offset, Endian.host),
      LwTypeCode.u32 || LwTypeCode.enumU32 => (offset) => data.getUint32(offset, Endian.host),
      LwTypeCode.i64 || LwTypeCode.u64 => (offset) => data.getInt64(offset, Endian.host),
      LwTypeCode.sgl => (offset) => data.getFloat32(offset, Endian.host),
      LwTypeCode.dbl => (offset) => data.getFloat64(offset, Endian.host),
      _ => null,
    };
    if (at == null) return null;
    final width = bytes.length ~/ count;
    return [for (var i = 0; i < count; i++) at(i * width)];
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
  const LvInterfaceUnit({
    required this.oid,
    required this.name,
    required this.isIndicator,
    required this.bounds,
    required this.type,
  });

  @override
  final int oid;

  final String? name;

  final bool isIndicator;

  final ({int left, int top}) bounds;

  final LwType? type;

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

extension LvSelectorRange on LwCaseRange {
  bool get isSingle => lowBound == LwCaseRangeBound.single && highBound == LwCaseRangeBound.single;

  bool get isClosed => lowBound == LwCaseRangeBound.inclusive && highBound == LwCaseRangeBound.inclusive;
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
    this.selectorRanges = const <LwCaseRange>[],
    this.selectorStrings = const <String>[],
    this.defaultFrame = 0,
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

  final List<LwCaseRange> selectorRanges;

  final List<String> selectorStrings;

  final int defaultFrame;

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
    required this.unlowerable,
  });

  final LvRegion root;

  final LvRefusal? unlowerable;

  final Map<int, LvEdge> edgeBySink;

  final Map<int, LvEdge> edgeBySource;

  final Map<int, int> ownerOfPort;

  final Set<int> sinkPorts;

  LvEdge? into(int port) => edgeBySink[port];

  LvEdge? outOf(int port) => edgeBySource[port];
}

const Set<String> _viSuffixes = {'.vi', '.vim'};

bool _isViFileName(String name) => _viSuffixes.any(name.toLowerCase().endsWith);

String lvLabelText(LwObject? object) {
  final own = object?.part?.textRecField.text ?? '';
  if (own.isNotEmpty) return own;
  final runs = object?.part?.textRecord?.runs;
  return runs != null && runs.length == 1 ? runs.single : '';
}

final RegExp _margins = RegExp(r'^[\x00-\x20]+|[\x00-\x20]+$');

String? _trimmed(String raw) {
  final text = raw.replaceAll(_margins, '');
  return text.isEmpty ? null : text;
}

({LvDataflow? dataflow, LvRefusal? refusal}) buildLvDataflow(
  LvViUnit unit, {
  LvDeclarations? declarations,
  LvClassResolver? resolveClass,
}) {
  try {
    return (dataflow: _Builder(unit, declarations ?? LvDeclarations(), resolveClass).build(), refusal: null);
  } on LvRefusedException catch (error) {
    return (dataflow: null, refusal: error.refusal);
  }
}

class _Builder {
  _Builder(this.unit, this.declarations, this.resolveClass);

  final LvViUnit unit;
  final LvDeclarations declarations;
  final LvClassResolver? resolveClass;

  LwVi get vi => unit.vi;

  final Map<String, LwDocument?> _classData = {};

  LwVi? _privateDataOf(List<String> qualifiedName) =>
      _classData.putIfAbsent(qualifiedName.join(':'), () => resolveClass?.call(qualifiedName))?.doc.vi;

  final edgeBySink = <int, LvEdge>{};
  final edgeBySource = <int, LvEdge>{};
  final ownerOfPort = <int, int>{};
  final sinkPorts = <int>{};
  final Map<LwObject, LvEdge> _edgeOfWire = {};
  LvRefusal? _unlowerable;

  LvDataflow build() {
    final root = vi.blockDiagram.root!;
    final frame = root.children.where((child) => child.kind == LwObjectKind.frame).firstOrNull;
    if (frame == null) lvRefuse(LvRefusalKind.noDiagram, 'the diagram has no top-level frame');
    final wires = <LwObject>[];
    void gather(LwObject object) {
      switch (object.kind) {
        case LwObjectKind.wire:
          wires.add(object);
        case LwObjectKind.callLibrary:
          _unlowerable ??= LvRefusal(LvRefusalKind.foreignCall, lvForeignCallDetail(object), oid: object.oid);
        case LwObjectKind.variable:
          _unlowerable ??= LvRefusal(
            LvRefusalKind.variable,
            'the diagram reads or writes a local or global variable',
            oid: object.oid,
          );
        case LwObjectKind.viServerReference:
          _unlowerable ??= LvRefusal(
            LvRefusalKind.viServerReference,
            'the diagram takes a VI Server reference',
            oid: object.oid,
          );
        case _:
      }
      object.children.forEach(gather);
    }

    gather(root);
    wires.forEach(_addEdge);
    return LvDataflow(
      root: _region(frame),
      edgeBySink: edgeBySink,
      edgeBySource: edgeBySource,
      ownerOfPort: ownerOfPort,
      sinkPorts: sinkPorts,
      unlowerable: _unlowerable,
    );
  }

  void _addEdge(LwObject object) {
    final wire = object.wire!;
    final ends = <LwObject>[];
    for (final end in wire.terminals) {
      if (end == null) {
        lvRefuse(LvRefusalKind.endpointBinding, 'a signal endpoint resolves to no heap object', oid: object.oid);
      }
      ends.add(end);
    }
    final source = wire.source;
    if (source == null) {
      lvRefuse(
        LvRefusalKind.wireDirection,
        'signal has no single source endpoint among ${ends.length}; exactly one endpoint must read as a producer',
        oid: object.oid,
      );
    }
    final carried = wire.type;
    if (carried == null) lvRefuse(LvRefusalKind.wireType, 'signal carries no decoded type', oid: object.oid);
    final type = lvWireTypeOf(carried, declarations, _privateDataOf);
    if (!type.isMapped) {
      lvRefuse(LvRefusalKind.wireType, type.value.note ?? 'wire type is unmapped', oid: object.oid);
    }
    for (final declaration in lvDeclarationClosure(type.declarations)) {
      if (declaration.undeclarable case final why?) {
        lvRefuse(
          LvRefusalKind.typeDeclaration,
          'the wire\'s type spells ${declaration.name}, and $why',
          oid: object.oid,
        );
      }
    }
    final sinks = [
      for (final end in ends)
        if (end.oid != source.oid) end.oid,
    ];
    final edge = LvEdge(signalOid: object.oid, source: source.oid, sinks: sinks, type: type);
    _edgeOfWire[object] = edge;
    edgeBySource[edge.source] = edge;
    for (final sink in sinks) {
      edgeBySink[sink] = edge;
      sinkPorts.add(sink);
    }
  }

  LvRegion _region(LwObject frame, {bool inPlace = false}) {
    final units = <LvUnit>[];
    for (final child in frame.children) {
      for (final object in child.class$ == LwObjectClass.sourceNode ? child.children : [child]) {
        if (inPlace && object.kind == LwObjectKind.borderNode) continue;
        if (_unitOf(object) case final unit?) units.add(unit);
      }
    }
    return LvRegion(
      frameOid: frame.oid,
      units: units,
      edges: [
        for (final wire in frame.frame!.signals)
          if (_edgeOfWire[wire] case final edge?) edge,
      ],
    );
  }

  LvUnit? _unitOf(LwObject object) => switch (object.kind) {
    LwObjectKind.terminalHolder => switch (object.terminalHolder!.role) {
      LwTerminalHolderRole.constant => _constUnit(object),
      LwTerminalHolderRole.panel => _interfaceUnit(object),
      _ => null,
    },
    LwObjectKind.subVi => _subViUnit(object),
    LwObjectKind.structure ||
    LwObjectKind.loop ||
    LwObjectKind.flatSequence ||
    LwObjectKind.caseStructure ||
    LwObjectKind.inPlaceElementStructure =>
      object.class$ == LwObjectClass.xnode ? _primUnit(object) : _structUnit(object),
    LwObjectKind.node => _primUnit(object),
    LwObjectKind.compoundArithmetic ||
    LwObjectKind.bundleByName ||
    LwObjectKind.borderNode ||
    LwObjectKind.primitive ||
    LwObjectKind.callLibrary ||
    LwObjectKind.variable ||
    LwObjectKind.propertyNode ||
    LwObjectKind.invokeNode => _primUnit(
      object,
    ),
    _ => null,
  };

  LvConstUnit _constUnit(LwObject holder) {
    ownerOfPort[holder.oid] = holder.oid;
    final shown = holder.terminalHolder!.dcoRef;
    final constant = shown?.constant;
    return LvConstUnit(
      oid: holder.oid,
      port: holder.oid,
      constant: constant == null ? null : LvConstant(constant.constValue, holder.typeDescIndex ?? shown!.typeDescIndex),
      label: _trimmed(lvLabelText(constant?.ddoRef?.control?.label)),
    );
  }

  LvInterfaceUnit _interfaceUnit(LwObject holder) {
    ownerOfPort[holder.oid] = holder.oid;
    final terminal = holder.terminalHolder!;
    return LvInterfaceUnit(
      oid: holder.oid,
      name: _trimmed(terminal.name),
      isIndicator: terminal.direction == LwTerminalHolderDirection.sink,
      bounds: (left: holder.bounds.left, top: holder.bounds.top),
      type: holder.typeDescIndex ?? terminal.dcoRef?.typeDescIndex,
    );
  }

  LvSubViUnit _subViUnit(LwObject object) {
    final call = object.subVi!;
    final ports = <int>[], inputs = <int>[], outputs = <int>[];
    for (final holder in call.node.terminals) {
      ownerOfPort[holder.oid] = object.oid;
      ports.add(holder.oid);
      (holder.terminalHolder!.direction == LwTerminalHolderDirection.sink ? inputs : outputs).add(holder.oid);
    }
    final name = _trimmed(lvLabelText(call.node.label));
    return LvSubViUnit(
      oid: object.oid,
      classCode: object.class$.value,
      calleeName: name != null && _isViFileName(name) ? name : null,
      link: call.link,
      panePorts: ports,
      inputPorts: inputs,
      outputPorts: outputs,
    );
  }

  LvPrimUnit _primUnit(LwObject object) {
    final node = object.node!;
    final inputs = <int>[], outputs = <int>[];
    final roleFlags = <int, int>{}, drawnTop = <int, int>{};
    final invertedPorts = <int>{};
    final memberName = <int, String>{};
    for (final holder in node.terminals) {
      final port = holder.oid;
      final terminal = holder.terminalHolder!;
      ownerOfPort[port] = object.oid;
      (terminal.direction == LwTerminalHolderDirection.sink ? inputs : outputs).add(port);
      roleFlags[port] = terminal.dcoRef?.objFlagsWord ?? 0;
      if (terminal.dcoRef?.objFlagsCompoundArithmeticTerminal?.invert ?? false) invertedPorts.add(port);
      if (_trimmed(terminal.name) case final name?) memberName[port] = name;
      drawnTop[port] = terminal.attach.v;
    }
    final primResId = object.primitive?.primResId;
    return LvPrimUnit(
      oid: object.oid,
      classCode: object.class$.value,
      op: primResId == null ? null : PrimOp.of(primResId),
      primResId: primResId,
      label: _trimmed(lvLabelText(node.label)),
      inputPorts: inputs,
      outputPorts: outputs,
      portRoleFlags: roleFlags,
      portDrawnTop: drawnTop,
      compoundOperation: object.objFlagsCompoundArithmetic?.operation,
      unbundles: object.objFlagsBundleByName?.unbundle,
      invertedPorts: invertedPorts,
      portMemberName: memberName,
    );
  }

  static const Map<LwObjectClass, LvStructureKind> _kinds = {
    LwObjectClass.forLoop: LvStructureKind.forLoop,
    LwObjectClass.whileLoop: LvStructureKind.whileLoop,
    LwObjectClass.caseStructure: LvStructureKind.caseStructure,
    LwObjectClass.disableStructure: LvStructureKind.disableStructure,
    LwObjectClass.flatSequence: LvStructureKind.flatSequence,
    LwObjectClass.inPlaceElementStructure: LvStructureKind.inPlaceElement,
  };

  static LvTerminalRole? _roleOf(LwTerminalHolderRole role, LvStructureKind kind) => switch (role) {
    LwTerminalHolderRole.tunnel => switch (kind) {
      LvStructureKind.forLoop || LvStructureKind.whileLoop => LvTerminalRole.loopTunnel,
      LvStructureKind.caseStructure => LvTerminalRole.caseTunnel,
      LvStructureKind.disableStructure => LvTerminalRole.disableTunnel,
      LvStructureKind.inPlaceElement => LvTerminalRole.inPlaceTunnel,
      LvStructureKind.flatSequence => null,
    },
    LwTerminalHolderRole.shiftLeft => LvTerminalRole.leftShiftRegister,
    LwTerminalHolderRole.shiftRight => LvTerminalRole.rightShiftRegister,
    LwTerminalHolderRole.iteration => LvTerminalRole.iteration,
    LwTerminalHolderRole.count => LvTerminalRole.count,
    LwTerminalHolderRole.loopCondition => LvTerminalRole.conditional,
    LwTerminalHolderRole.tunnelCondition => LvTerminalRole.tunnelCondition,
    LwTerminalHolderRole.selector => LvTerminalRole.selector,
    LwTerminalHolderRole.sequenceTunnel => LvTerminalRole.sequenceTunnel,
    LwTerminalHolderRole.frameTunnel => LvTerminalRole.sequenceBorder,
    LwTerminalHolderRole.plain ||
    LwTerminalHolderRole.constant ||
    LwTerminalHolderRole.panel ||
    LwTerminalHolderRole.sequenceLocal ||
    LwTerminalHolderRole.feedback ||
    LwTerminalHolderRole.inPlaceValue ||
    LwTerminalHolderRole.inPlaceElement => null,
  };

  LvStructUnit _structUnit(LwObject object) {
    final kind = _kinds[object.class$];
    if (kind == null) {
      lvRefuse(
        LvRefusalKind.structure,
        'structure class 0x${object.class$.value.toRadixString(16)} '
        '(${object.class$.name ?? 'unknown'}) has no modeled control flow',
        oid: object.oid,
      );
    }
    final structure = object.structure!;
    final parts = [object, ...?object.flatSequence?.sequenceFrames];
    final frames = [for (final part in parts) ...part.structure!.frames];
    final frameOids = {for (final frame in frames) frame.oid};
    final borders = <LwObject>{
      for (final part in parts)
        for (final holder in part.structure!.node.terminals)
          if (holder.terminalHolder!.dcoRef case final border?) border,
      if (object.loop case final loop?) ...[?loop.iteration, ?loop.condition, ...loop.tunnelConditions],
    };
    final terminals = <LvStructTerminal>[];
    for (final border in borders) {
      final members = border.terminal?.terminals ?? const <LwObject>[];
      if (members.isEmpty) continue;
      final role = _roleOf(members.first.terminalHolder!.role, kind);
      if (role == null) continue;
      LwObject? outer;
      final inner = <int, int>{};
      for (final holder in members) {
        ownerOfPort[holder.oid] = object.oid;
        final frame = holder.terminalHolder!.frame;
        if (frame != null && frameOids.contains(frame.oid)) {
          inner[frame.oid] = holder.oid;
        } else {
          outer = holder;
        }
      }
      final partner = switch (role) {
        LvTerminalRole.leftShiftRegister || LvTerminalRole.rightShiftRegister => [
          for (final holder in members) ?holder.terminalHolder!.pair,
        ].firstOrNull?.terminalHolder!.dcoRef?.oid,
        LvTerminalRole.tunnelCondition => border.terminal!.tunnelRef?.oid,
        _ => null,
      };
      terminals.add(
        LvStructTerminal(
          oid: border.oid,
          role: role,
          outerPort: outer?.oid,
          innerPorts: inner,
          autoIndexing: border.tunnel?.indexes ?? false,
          partnerOid: partner,
          outerIsSink: outer?.terminalHolder!.direction == LwTerminalHolderDirection.sink,
          polarity: role == LvTerminalRole.conditional
              ? ((border.objFlagsConditionalTerminal?.stopIfTrue ?? false)
                    ? LvConditionalPolarity.stopIfTrue
                    : LvConditionalPolarity.continueIfTrue)
              : null,
        ),
      );
    }
    final inPlace = kind == LvStructureKind.inPlaceElement;
    final clusterPairs = inPlace ? _inPlacePairs(object, frames, terminals) : const <LvInPlaceClusterPair>[];
    final choice = object.caseStructure;
    return LvStructUnit(
      oid: object.oid,
      kind: kind,
      terminals: terminals,
      inPlaceClusterPairs: clusterPairs,
      frames: [for (final frame in frames) _region(frame, inPlace: inPlace)],
      displayedFrame: structure.shown?.frame?.index ?? frames.length,
      displayedCase: _trimmed(lvLabelText(structure.selectorLabel)),
      selectorRanges: switch (choice) {
        null => const [],
        final choice when choice.selectRangeList.isEmpty => choice.selectRangeList2,
        final choice => choice.selectRangeList,
      },
      selectorStrings: choice?.selectStringList ?? const [],
      defaultFrame: choice?.defaultFrame?.frame?.index ?? 0,
    );
  }

  List<LvInPlaceClusterPair> _inPlacePairs(
    LwObject structure,
    List<LwObject> frames,
    List<LvStructTerminal> terminals,
  ) {
    final borders = [
      if (frames.length == 1)
        for (final child in frames.single.children)
          if (child.kind == LwObjectKind.borderNode) child,
    ];
    if (borders.isEmpty || borders.any((border) => border.class$ != LwObjectClass.decomposeClusterNode)) {
      lvRefuse(
        LvRefusalKind.structure,
        'an In Place Element structure whose border nodes are '
        '${borders.map((border) => '0x${border.class$.value.toRadixString(16)}').join(', ')} '
        'has no modeled control flow; only Unbundle/Bundle Cluster Elements do',
        oid: structure.oid,
      );
    }
    final frame = frames.single.oid;
    final outerOf = {
      for (final holder in structure.structure!.node.terminals)
        if (holder.terminalHolder!.role == LwTerminalHolderRole.inPlaceValue) holder.terminalHolder!.dcoRef: holder,
    };
    final pairs = <LvInPlaceClusterPair>[];
    for (final border in borders) {
      final value = border.node!.terminals
          .where((holder) => holder.terminalHolder!.role == LwTerminalHolderRole.inPlaceValue)
          .map((holder) => outerOf[holder.terminalHolder!.dcoRef])
          .singleOrNull;
      if (value == null) {
        lvRefuse(LvRefusalKind.structure, 'an In Place Element border node draws no cluster terminal', oid: border.oid);
      }
      final valueTerminal = value.terminalHolder!;
      ownerOfPort[value.oid] = structure.oid;
      final left = valueTerminal.direction == LwTerminalHolderDirection.sink;
      terminals.add(
        LvStructTerminal(
          oid: valueTerminal.dcoRef!.oid,
          role: LvTerminalRole.inPlaceArray,
          outerPort: value.oid,
          innerPorts: const {},
          autoIndexing: false,
          partnerOid: null,
          outerIsSink: left,
        ),
      );
      final members = <({String name, int elementOut, int elementIn})>[];
      for (final holder in border.node!.terminals) {
        final element = holder.terminalHolder!;
        if (element.role != LwTerminalHolderRole.inPlaceElement) continue;
        ownerOfPort[holder.oid] = structure.oid;
        terminals.add(
          LvStructTerminal(
            oid: element.dcoRef!.oid,
            role: LvTerminalRole.inPlaceElement,
            outerPort: null,
            innerPorts: {frame: holder.oid},
            autoIndexing: false,
            partnerOid: null,
            outerIsSink: false,
          ),
        );
        final partner = element.pair;
        if (!left) continue;
        final name = _trimmed(element.name);
        if (name == null || partner == null || _trimmed(partner.terminalHolder!.name) != name) {
          lvRefuse(
            LvRefusalKind.structure,
            'an Unbundle/Bundle Cluster Elements pair names different members, or none',
            oid: structure.oid,
          );
        }
        members.add((name: name, elementOut: holder.oid, elementIn: partner.oid));
      }
      final right = valueTerminal.pair;
      if (left) {
        if (right == null) lvRefuse(LvRefusalKind.structure, 'an In Place Element pair is uneven', oid: structure.oid);
        pairs.add(LvInPlaceClusterPair(clusterIn: value.oid, clusterOut: right.oid, members: members));
      }
    }
    return pairs;
  }
}
