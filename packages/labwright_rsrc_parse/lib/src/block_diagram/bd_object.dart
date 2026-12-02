/// The objects of a block diagram: [BdObject] with the fields [buildBlockDiagram] fills from
/// the heap records, [BdObjectClass] naming the object classes, [BdObjectKind] the roles, the
/// per-class payloads ([BdPayload]) and the case-selector ranges.
library;

import 'dart:typed_data';

import '../cells/object_summary.dart' show heapBlobs;
import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import '../heap/heap_object.dart';
import 'prim_ops.dart';

export '../generated/catalogue.dart' show BdObjectClass, BdObjectKind, ClassConfidence;

/// The `selectDefaultCase` value of a case structure without a default frame.
const int kViNoDefaultFrame = 255;

/// The frame index a case structure without a `selectDefaultCase` attribute defaults to.
const int kViFirstFrameIsDefault = 0;

/// How one end of a case-selector range is bounded.
enum ViSelectorBound {
  /// The range is one value.
  single(0),

  /// The end is inclusive.
  inclusive(1),

  /// The range is open at this end (`..N` or `N..`).
  unbounded(3);

  const ViSelectorBound(this.code);

  final int code;

  /// The bound with [code], or null for a code not listed.
  static ViSelectorBound? ofCode(int code) => switch (code) {
    0 => single,
    1 => inclusive,
    3 => unbounded,
    _ => null,
  };
}

/// One entry of a case structure's selector range list: the values [low]..[high] select
/// [frame]; a bound is null when its code is not a [ViSelectorBound].
class ViSelectorRange {
  const ViSelectorRange({
    required this.low,
    required this.high,
    required this.lowBound,
    required this.highBound,
    required this.frame,
  });

  final int low;

  final int high;

  final ViSelectorBound? lowBound;

  final ViSelectorBound? highBound;

  /// The index of the frame this range selects.
  final int frame;

  bool get isSingle => lowBound == ViSelectorBound.single && highBound == ViSelectorBound.single;

  bool get isClosed => lowBound == ViSelectorBound.inclusive && highBound == ViSelectorBound.inclusive;
}

/// What an object's class adds to the shared fields: a view of the row of the table the
/// class selects, with what the passes after the walk add.
sealed class BdPayload {
  static bool hasRow(BdObjectClass objectClass) => switch (objectClass) {
    BdObjectClass.constant ||
    BdObjectClass.caseStructure ||
    BdObjectClass.disableStructure ||
    BdObjectClass.eventStructure ||
    BdObjectClass.stackedSequence ||
    BdObjectClass.signal ||
    BdObjectClass.primitive ||
    BdObjectClass.callLibrary => true,
    _ => false,
  };
  static BdPayload? of(BdObject object) {
    final tables = object.tables, row = tables.object.payload[object.row];
    return switch (object.objectClass) {
      BdObjectClass.constant => BdConstant._(tables, row, object.row),
      BdObjectClass.caseStructure => BdCaseFrames._(tables, row),
      BdObjectClass.disableStructure ||
      BdObjectClass.eventStructure ||
      BdObjectClass.stackedSequence => BdFrames._(tables, row),
      BdObjectClass.signal => BdSignal._(tables, row, object.row),
      BdObjectClass.primitive => BdPrimitive._(tables, row),
      BdObjectClass.callLibrary => BdForeignCall._(tables, row),
      BdObjectClass.panelTerminal => BdPanelTerminal(),
      _ => null,
    };
  }
}

Uint8List heapBodyBytes(DocTables tables, int objectRow, int at, int length) {
  final blobs = heapBlobs[tables];
  if (blobs != null) return Uint8List.sublistView(blobs, at, at + length);
  final heaps = tables.heap, sections = tables.section;
  var heap = 0;
  while (heap + 1 < heaps.length && heaps.objectsFirst[heap + 1] <= objectRow) {
    heap++;
  }
  final section = heaps.section[heap];
  final start = sections.bodyAt[section] + at;
  return Uint8List.sublistView(
    sections.compressed[section] != 0 ? tables.inflated : tables.file,
    start,
    start + length,
  );
}

/// A constant's value: the flat bytes of its `constValue` attribute and what
/// [decodeBdConstValues] reads out of them.
final class BdConstant extends BdPayload {
  BdConstant._(DocTables tables, int row, int objectRow) {
    final constant = tables.bdConstant;
    final present = constant.present[row];
    scalar = constant.scalar[row] != 0;
    if (present & BdConstantField.raw.bit != 0) {
      raw = heapBodyBytes(tables, objectRow, constant.rawAt[row], constant.rawLen[row]);
    }
    if (present & BdConstantField.text.bit != 0) {
      text = tables.text(constant.textAt[row], constant.textLen[row]);
    }
  }

  /// The flat bytes of the `constValue` attribute.
  Uint8List? raw;

  /// Whether [raw] came from a scalar attribute width rather than a container blob.
  bool scalar = false;

  /// The constant's text, from the attribute's string form or the decoded bytes.
  String? text;
  num? numeric;
  bool? boolValue;

  /// A numeric array's elements in row-major order.
  List<num>? array;

  /// A string array's elements in row-major order.
  List<String>? textArray;

  /// The dimension sizes of [array] or [textArray].
  List<int>? arrayDims;
}

/// A structure that holds one frame per case, event or sequence step and shows one at a time.
class BdFrames extends BdPayload {
  BdFrames._(DocTables tables, int row)
    : dIdx = tables.bdFrames.present[row] & BdFramesField.dIdx.bit != 0 ? tables.bdFrames.dIdx[row] : null;

  /// The `dIdx` attribute.
  int? dIdx;

  /// The frame the structure shows: [dIdx] without its high bit.
  int get visibleFrameIndex => (dIdx ?? 0) & 0x7fffffff;
}

/// A case structure: its frames and the selector that picks one.
final class BdCaseFrames extends BdFrames {
  BdCaseFrames._(DocTables tables, int row) : super._(tables, row) {
    final frames = tables.bdFrames, ranges = tables.selectorRange, strings = tables.selectorString;
    if (frames.present[row] & BdFramesField.defaultFrame.bit != 0) defaultFrameIndex = frames.defaultFrame[row];
    final firstRange = frames.selectorRangesFirst[row], firstString = frames.selectorStringsFirst[row];
    selectorRanges = [
      for (var at = firstRange; at < firstRange + frames.selectorRangesCount[row]; at++)
        ViSelectorRange(
          low: ranges.low[at],
          high: ranges.high[at],
          lowBound: ViSelectorBound.ofCode(ranges.lowBound[at]),
          highBound: ViSelectorBound.ofCode(ranges.highBound[at]),
          frame: ranges.frame[at],
        ),
    ];
    selectorStrings = [
      for (var at = firstString; at < firstString + frames.selectorStringsCount[row]; at++)
        tables.text(strings.textAt[at], strings.textLen[at]),
    ];
  }
  List<ViSelectorRange> selectorRanges = const [];
  List<String> selectorStrings = const [];

  /// The default frame, null when the attribute holds [kViNoDefaultFrame].
  int? defaultFrameIndex;
}

/// A signal: the packed wire route and type word of the wire it draws.
final class BdSignal extends BdPayload {
  BdSignal._(DocTables tables, int row, int objectRow) {
    final signal = tables.bdSignal;
    final present = signal.present[row];
    if (present & BdSignalField.wireTable.bit != 0) {
      wireTableRaw = heapBodyBytes(tables, objectRow, signal.wireTableAt[row], signal.wireTableLen[row]);
    }
    if (present & BdSignalField.lastSignalKind.bit != 0) lastSignalKind = signal.lastSignalKind[row];
  }

  /// The `compressedWireTable` attribute, decoded by [decodeWireRoute] and
  /// [decodeWireBranchRoute].
  Uint8List? wireTableRaw;

  /// The `lastSignalKind` attribute; [ViSignalType] reads it.
  int? lastSignalKind;
}

/// A primitive node: which operation it performs.
final class BdPrimitive extends BdPayload {
  BdPrimitive._(DocTables tables, int row)
    : primResId = tables.bdPrimitive.present[row] != 0 ? tables.bdPrimitive.primResId[row] : null;

  /// The `primResID` attribute; [PrimOp] names the ids.
  int? primResId;
  String? get primName {
    final id = primResId;
    return id == null ? null : PrimOp.fromId(id)?.opName;
  }
}

/// A Call Library Function node: the library and symbol it calls.
final class BdForeignCall extends BdPayload {
  BdForeignCall._(DocTables tables, int row) {
    final call = tables.bdForeignCall;
    final present = call.present[row];
    if (present & BdForeignCallField.libraryPath.bit != 0) {
      libraryPath = tables.text(call.libraryPathAt[row], call.libraryPathLen[row]);
    }
    if (present & BdForeignCallField.entryPoint.bit != 0) {
      entryPoint = tables.text(call.entryPointAt[row], call.entryPointLen[row]);
    }
  }

  /// The library path record.
  String? libraryPath;

  /// The symbol name record.
  String? entryPoint;
}

/// A front-panel terminal: what the data-space join learned from the panel control it
/// references.
final class BdPanelTerminal extends BdPayload {
  /// Whether the panel control is an indicator; null until the join runs or when the control
  /// was not found.
  bool? isIndicator;
}

/// One object of a block-diagram heap.
class BdObject extends HeapObject {
  BdObject.row(DocTables tables, int row) : this._(tables, row, BdObjectClass.fromCode(tables.object.classCode[row]));
  BdObject._(super.tables, super.row, this.objectClass)
    : category = tables.object.termCount[row] >= 1 ? BdObjectKind.terminalCluster : objectClass.category,
      super.row();
  BdObject({required super.oid, required super.kind, required super.offset})
    : objectClass = BdObjectClass.fromCode(kind),
      category = BdObjectClass.fromCode(kind).category {
    if (BdPayload.hasRow(objectClass)) tables.object.payload[row] = 0;
  }
  final BdObjectClass objectClass;

  /// The class's role, a terminal cluster for an object with a size record, until
  /// [buildBlockDiagram] promotes an unknown class that looks like a node to a node.
  BdObjectKind category;

  /// The class's payload, see [BdPayload.of].
  late final BdPayload? payload = BdPayload.of(this);
  T? _as<T extends BdPayload>() {
    final payload = this.payload;
    return payload is T ? payload : null;
  }

  BdConstant? get constant => _as();
  BdFrames? get frames => _as();
  BdCaseFrames? get caseFrames => _as();
  BdSignal? get signal => _as();
  BdPrimitive? get primitive => _as();
  BdForeignCall? get foreignCall => _as();
  BdPanelTerminal? get panelTerminal => _as();
  bool get hasTermBounds => tables.object.present[row] & ObjectField.termBounds.bit != 0;

  /// The `termBMPs` attribute: which glyph the terminal draws.
  int? get termBmp {
    final detail = tables.object.detail[row];
    return detail >= 0 && tables.objectDetail.present[detail] & ObjectDetailField.termBmp.bit != 0
        ? tables.objectDetail.termBmp[detail]
        : null;
  }

  /// The `structColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get structRgb => chromeRgb;
  set structRgb(int? rgb) => chromeRgb = rgb;
  @override
  bool get isTextLabel => objectClass == BdObjectClass.textLabel;
  @override
  bool get isControlTerminal => objectClass.isControlTerminal;
  @override
  bool get isPane => objectClass == BdObjectClass.pane;
}

/// What the block-diagram classes share beyond their catalogue entries.
extension BdObjectClassRoles on BdObjectClass {
  static final List<bool> _controlTerminal = [
    for (final objectClass in BdObjectClass.values) kBdControlTerminalClasses.contains(objectClass),
  ];
  bool get isUnknown => this == BdObjectClass.unknown;

  /// Whether the class is one of the typed control bodies that carry a value.
  bool get isControlTerminal => _controlTerminal[index];

  /// Whether a signal's endpoint reference can target the class: a terminal holder inside a node
  /// or a front-panel terminal.
  bool get isSignalEndpoint => this == BdObjectClass.terminalHolder || this == BdObjectClass.panelTerminal;
}

/// The block-diagram classes of the typed control bodies that carry a value: numeric, boolean,
/// enum/ring, path and string.
const kBdControlTerminalClasses = {
  BdObjectClass.numeric,
  BdObjectClass.boolean,
  BdObjectClass.enumRing,
  BdObjectClass.path,
  BdObjectClass.string,
};

/// Pixels a wire's attach point moves left of a right shift register's column centre.
const int kShiftRegisterColumnLeftOffset = 4;

/// Pixels a wire's attach point moves right of a left shift register's column centre.
const int kShiftRegisterColumnRightOffset = 4;

/// Classes of a node's terminal strip, the column of terminals along its edge.
const kBdTerminalStripClasses = {BdObjectClass.byNameTerminal, BdObjectClass.bundleTerminal};

/// Width in pixels of a terminal strip's attach box.
const int kTerminalStripColumnWidth = 8;

/// Pixels a wire's target lies left of a terminal strip's attach point.
const int kTerminalStripTargetLeftOffset = 8;
