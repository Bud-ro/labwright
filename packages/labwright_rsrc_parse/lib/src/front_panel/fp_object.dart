/// The objects of a front panel: [FpObject] with the fields [buildFrontPanel] fills from the
/// heap records, [FpObjectClass] naming the object classes, [FpObjectKind] the roles and the
/// per-class payloads ([FpPayload]).
library;

import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import '../heap/heap_object.dart';
import '../heap/obj_flags.dart';

export '../generated/catalogue.dart' show ClassConfidence, FpObjectClass, FpObjectKind;

/// What an object's class adds to the shared fields, read from the row of the table the class
/// selects.
sealed class FpPayload {
  static bool hasRow(FpObjectClass objectClass) => switch (objectClass) {
    FpObjectClass.numeric || FpObjectClass.enumRing || FpObjectClass.graph => true,
    _ => false,
  };
  static FpPayload? of(FpObject object) {
    final tables = object.tables, row = tables.object.payload[object.row];
    return switch (object.objectClass) {
      FpObjectClass.dco => FpDataObject._(object),
      FpObjectClass.numeric || FpObjectClass.enumRing => FpNumericRange._(tables, row),
      FpObjectClass.graph => FpGraph._(tables, row),
      _ => null,
    };
  }
}

/// A control's data object: where it sits on the connector pane.
final class FpDataObject extends FpPayload {
  FpDataObject._(FpObject object) {
    final tables = object.tables, detail = tables.object.detail[object.row];
    if (detail >= 0 && tables.objectDetail.present[detail] & ObjectDetailField.conNum.bit != 0) {
      conNum = tables.objectDetail.conNum[detail];
    }
  }

  /// The `conNum` attribute: the control's connector-pane terminal, [kViNotOnPane] off the
  /// pane; a control saved without it sits on terminal 0.
  int? conNum;
}

/// A numeric control's range.
final class FpNumericRange extends FpPayload {
  FpNumericRange._(DocTables tables, int row) {
    final range = tables.fpNumericRange;
    if (range.present[row] & FpNumericRangeField.min.bit != 0) min = range.min[row];
    if (range.present[row] & FpNumericRangeField.max.bit != 0) max = range.max[row];
  }

  /// The `stdNumMin` attribute.
  double? min;

  /// The `stdNumMax` attribute.
  double? max;
}

/// A graph or chart: its plots.
final class FpGraph extends FpPayload {
  FpGraph._(DocTables tables, int row) {
    final graph = tables.fpGraph, names = tables.plotName, colors = tables.plotColor;
    final firstName = graph.plotNamesFirst[row], firstColor = graph.plotColorsFirst[row];
    plotNames = [
      for (var at = firstName; at < firstName + graph.plotNamesCount[row]; at++)
        tables.text(names.textAt[at], names.textLen[at]),
    ];
    plotColors = [for (var at = firstColor; at < firstColor + graph.plotColorsCount[row]; at++) colors.rgb[at]];
  }

  /// One name per plot-name record.
  List<String> plotNames = const [];

  /// The `plotColor` attributes as `0xRRGGBB`, one per plot.
  List<int> plotColors = const [];
}

/// Which terminal of the connector pane each panel control is wired to, read from its `conNum`
/// attribute: a control saved without the attribute sits on terminal 0, and this word marks one
/// that is not on the pane at all.
const int kViNotOnPane = 0xff;

/// One object of a front-panel heap.
class FpObject extends HeapObject {
  FpObject.row(super.tables, super.row)
    : objectClass = FpObjectClass.fromCode(tables.object.classCode[row]),
      super.row();
  FpObject({required super.oid, required super.kind, required super.offset})
    : objectClass = FpObjectClass.fromCode(kind) {
    if (FpPayload.hasRow(objectClass)) tables.object.payload[row] = 0;
  }
  final FpObjectClass objectClass;

  /// The class's role; any object with a size record is a terminal cluster.
  FpObjectKind get category => termCount >= 1 ? FpObjectKind.terminalCluster : objectClass.category;

  /// The class's payload, see [FpPayload.of].
  late final FpPayload? payload = FpPayload.of(this);
  T? _as<T extends FpPayload>() {
    final payload = this.payload;
    return payload is T ? payload : null;
  }

  FpDataObject? get dataObject => _as();
  FpNumericRange? get numericRange => _as();
  FpGraph? get graph => _as();

  /// Whether a typed data object is an indicator, from its [ViObjFlag.indicator] bit; null for
  /// any other object.
  bool? get isIndicator => dataObject == null || typeDescIdx == null ? null : hasFlag(ViObjFlag.indicator);

  /// The `borderColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get borderRgb => chromeRgb;
  @override
  bool get isTextLabel => objectClass == FpObjectClass.textLabel;
  @override
  bool get isControlTerminal => objectClass.isControlTerminal;
  @override
  bool get isPane => objectClass == FpObjectClass.pane;
}

/// What the front-panel classes share beyond their catalogue entries.
extension FpObjectClassRoles on FpObjectClass {
  bool get isUnknown => this == FpObjectClass.unknown;

  /// Whether the class is one of the typed controls that carry a value.
  bool get isControlTerminal => switch (this) {
    FpObjectClass.numeric ||
    FpObjectClass.boolean ||
    FpObjectClass.enumRing ||
    FpObjectClass.path ||
    FpObjectClass.string => true,
    _ => false,
  };
}

String _fmtNum(double v) => v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();

/// A control's range as `lo … hi`, `≥ lo` or `≤ hi`; null when neither bound is finite or
/// the bounds are inverted.
String? formatControlRange(double? min, double? max) {
  if (min?.isNaN == true || max?.isNaN == true) return null;
  final lo = (min != null && min.isFinite) ? min : null;
  final hi = (max != null && max.isFinite) ? max : null;
  if (lo == null && hi == null) return null;
  if (lo != null && hi != null) return lo >= hi ? null : '${_fmtNum(lo)} … ${_fmtNum(hi)}';
  return lo != null ? '≥ ${_fmtNum(lo)}' : '≤ ${_fmtNum(hi!)}';
}
